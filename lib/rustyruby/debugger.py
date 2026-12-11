"""LLDB commands for a synchronous rustyruby source-debugging prototype."""

import hashlib
import json
import os
from pathlib import Path
import shlex

import lldb


manifest = None
STEP_LIMIT = 100


def validate():
    if manifest is None:
        raise ValueError("load a debug build with rb-load first")
    for filename, expected in manifest["hashes"].items():
        path = Path(filename)
        if not path.is_file() or hashlib.sha256(path.read_bytes()).hexdigest() != expected:
            raise ValueError("stale debug build: " + filename + "; rebuild before debugging")


def target_for(debugger):
    validate()
    target = debugger.GetSelectedTarget()
    if str(target.GetExecutable()) != manifest["executable"]:
        raise ValueError("selected target differs from the loaded Ruby source map")
    return target


def location(frame):
    entry = frame.GetLineEntry()
    if not entry.IsValid() or str(entry.GetFileSpec()) != manifest["generated_source"]:
        return None
    return manifest["locations"].get(str(entry.GetLine()))


def stopped_thread(target):
    process = target.GetProcess()
    if process.GetState() != lldb.eStateStopped:
        raise ValueError("process is not stopped")
    return process.GetSelectedThread()


def describe(target, result):
    process = target.GetProcess()
    output = process.GetSTDOUT(65536)
    errors = process.GetSTDERR(65536)
    if output:
        result.AppendMessage(output.rstrip())
    if errors:
        result.AppendMessage(errors.rstrip())
    if process.GetState() == lldb.eStateExited:
        result.AppendMessage("Process exited: " + str(process.GetExitStatus()))
        return
    thread = stopped_thread(target)
    frame = thread.GetSelectedFrame()
    source = location(frame)
    if source:
        path, line = source
        text = Path(path).read_text().splitlines()[line - 1]
        result.AppendMessage(f"Ruby {path}:{line} [{frame.GetFunctionName()}]\n  {line}: {text.strip()}")
    else:
        result.AppendMessage("Native stop (no Ruby mapping): " + str(frame))


def command(function):
    def invoke(debugger, text, result, internal_dict):
        try:
            function(debugger, shlex.split(text), result)
        except (ValueError, OSError, KeyError, IndexError) as error:
            result.SetError(str(error))
    return invoke


@command
def rb_load(debugger, args, result):
    global manifest
    if len(args) != 1:
        raise ValueError("usage: rb-load SOURCE-MAP.json")
    manifest = json.loads(Path(args[0]).read_text())
    if manifest["version"] != 1:
        manifest = None
        raise ValueError("unsupported source-map version")
    validate()
    debugger.SetAsync(False)
    target = debugger.CreateTarget(manifest["executable"])
    if not target.IsValid():
        raise ValueError("could not create native target")
    result.AppendMessage("Ruby source map loaded. Commands: rb-break FILE:LINE, rb-run [ARGS], rb-next, rb-step, rb-continue, rb-where, rb-locals [NAME]")


@command
def rb_break(debugger, args, result):
    target = target_for(debugger)
    if len(args) != 1 or ":" not in args[0]:
        raise ValueError("usage: rb-break FILE:LINE")
    name, line = args[0].rsplit(":", 1)
    line = int(line)
    files = {value[0] for value in manifest["locations"].values()}
    matches = [path for path in files if path == str(Path(name).resolve())]
    if not matches:
        matches = [path for path in files if Path(path).name == name]
    if len(matches) != 1:
        raise ValueError("source file is missing or ambiguous; use its full path")
    source = [matches[0], line]
    lines = [int(generated) for generated, original in manifest["locations"].items() if original == source]
    addresses = set()
    ids = []
    for generated in sorted(lines):
        bp = target.BreakpointCreateByLocation(manifest["generated_source"], generated)
        enabled = False
        for stop in bp:
            address = stop.GetAddress()
            entry = address.GetLineEntry()
            actual = manifest["locations"].get(str(entry.GetLine()))
            key = address.GetLoadAddress(target)
            if str(entry.GetFileSpec()) == manifest["generated_source"] and actual == source and key not in addresses:
                addresses.add(key)
                enabled = True
            else:
                stop.SetEnabled(False)
        if enabled:
            ids.append(bp.GetID())
        else:
            target.BreakpointDelete(bp.GetID())
    if not ids:
        raise ValueError("no executable location for that Ruby line")
    result.AppendMessage(f"Ruby breakpoint {source[0]}:{line}: {len(addresses)} native location(s), LLDB IDs {ids}")


@command
def rb_run(debugger, args, result):
    target = target_for(debugger)
    process = target.GetProcess()
    if process.IsValid() and process.GetState() not in (lldb.eStateExited, lldb.eStateInvalid, lldb.eStateDetached):
        raise ValueError("process already exists; use rb-continue or kill it first")
    target.LaunchSimple(args, None, os.getcwd())
    describe(target, result)


@command
def rb_continue(debugger, args, result):
    target = target_for(debugger)
    stopped_thread(target)
    error = target.GetProcess().Continue()
    if error.Fail():
        raise ValueError(error.GetCString())
    describe(target, result)


def step(debugger, result, into):
    target = target_for(debugger)
    thread = stopped_thread(target)
    frame = thread.GetFrameAtIndex(0)
    original = (location(frame), frame.GetFunctionName())
    for _ in range(STEP_LIMIT):
        if into:
            thread.StepInto(lldb.eOnlyThisThread)
        else:
            thread.StepOver(lldb.eOnlyThisThread)
        if target.GetProcess().GetState() != lldb.eStateStopped:
            break
        # Never silently step past another breakpoint, signal, or exception.
        if thread.GetStopReason() != lldb.eStopReasonPlanComplete:
            break
        frame = thread.GetFrameAtIndex(0)
        current = location(frame)
        if current and (current, frame.GetFunctionName()) != original:
            break
        if into and not current:
            thread.StepOut()
            if target.GetProcess().GetState() != lldb.eStateStopped or thread.GetStopReason() != lldb.eStopReasonPlanComplete:
                break
            frame = thread.GetFrameAtIndex(0)
            current = location(frame)
            if current and (current, frame.GetFunctionName()) != original:
                break
    else:
        result.AppendMessage("Ruby step limit reached; use native LLDB to inspect this stop.")
    describe(target, result)


@command
def rb_next(debugger, args, result):
    step(debugger, result, False)


@command
def rb_step(debugger, args, result):
    step(debugger, result, True)


@command
def rb_where(debugger, args, result):
    describe(target_for(debugger), result)


@command
def rb_locals(debugger, args, result):
    frame = stopped_thread(target_for(debugger)).GetSelectedFrame()
    found = False
    for value in frame.GetVariables(True, True, False, True):
        raw = value.GetName() or ""
        name = raw[2:] if raw.startswith("v_") else raw
        if args and name not in args:
            continue
        found = True
        rendered = value.GetValue() or value.GetSummary() or str(value)
        result.AppendMessage(f"{name} = {rendered}")
    if not found:
        result.AppendMessage("No matching locals available at this stop.")


def __lldb_init_module(debugger, internal_dict):
    for name in ("load", "break", "run", "continue", "next", "step", "where", "locals"):
        debugger.HandleCommand(f"command script add -f {__name__}.rb_{name} rb-{name}")
