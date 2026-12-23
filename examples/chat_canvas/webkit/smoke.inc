// Fixed integration test, opt-in and on a disposable session.
- (void)webView:(WKWebView *)view didFinishNavigation:(WKNavigation *)navigation {
    if (!getenv("CANVAS_SMOKE")) return;
    NSString *test =
    @"const sleep=()=>new Promise(r=>setTimeout(r,250));"
    "async function wait(fn){for(let i=0;i<800;i++){if(fn())return;await sleep()}throw Error(document.body.innerText.slice(-500))}"
    "const find=s=>document.querySelector(s);"
    "await wait(()=>!find('#send').disabled);"
    "find('#example').click();find('#send').click();"
    "await wait(()=>find('#error').textContent || (!find('#send').disabled && !find('iframe').hidden));"
    "if(find('#error').textContent)throw Error(find('#error').textContent);"
    "await wait(()=>find('iframe').dataset.checked);if(find('iframe').dataset.checked!=='passed')throw Error('Canvas check failed');"
    "find('nav button').click();"
    "if(!find('.decision button.primary'))throw Error('missing question');"
    "find('.decision button.primary').click();"
    "await wait(()=>find('#error').textContent||(!find('#send').disabled && find('#turn4')));"
    "if(find('#error').textContent)throw Error(find('#error').textContent);"
    "if(!find('#detail').innerText.includes('In chat'))throw Error('Decision not recorded');"
    "find('nav button:nth-child(5)').click();"
    "if(find('#detail').querySelectorAll('p').length!==2)throw Error('Missing revised canvas');"
    "return find('#messages').innerText+' / '+find('nav').innerText+' / '+find('#detail').innerText;";
    [view callAsyncJavaScript:test arguments:@{} inFrame:nil inContentWorld:WKContentWorld.defaultClientWorld
        completionHandler:^(id result, NSError *error) {
            if (error) { NSLog(@"Smoke failed %@", error); exit(1); }
            NSLog(@"Smoke passed %@", result);
            [view.window performClose:nil];
        }];
}
