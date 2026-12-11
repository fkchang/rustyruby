# Contact manager surface

Mode: Operate. This uses the shared editor runtime's native visual language.
Use Kit's theme, platform font, inputs, buttons, tab bar and OS prompts. No custom
brand treatment, decorative assets or web shell.

The fixed sidebar holds record search, New contact, results and Refresh list.
The main region holds reusable editor tabs, saved/unsaved status, labeled fields,
inline validation and Save/Revert/Close actions. The default window is 1040 by
720 logical pixels, with an 800 by 560 minimum. Both the list and form region
scroll; the action row stays below the form region.

Errors use the Kit danger color and describe recovery. Empty validation messages
do not reserve space. Dirty state appears both in the tab title and editor status.
The OS Save/Discard/Cancel sheet owns protected-exit decisions and keyboard focus.
Save is primary; Revert and Close are secondary. Loading, empty search, empty
database, failed load and failed save have explicit states.

Preserve component instances while switching tabs. Closing removes the actual
tab; reopening an existing record restores saved values or selects its open tab.
No close control that merely hides content and leaves an unusable tab behind.
