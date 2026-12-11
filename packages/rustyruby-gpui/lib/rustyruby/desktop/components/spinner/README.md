# spinner

Native GPUI Kit spinner displayed only while the activity is running. Rendering does not start background work.

From this directory:

```sh
rustyrb component check .
rustyrb component demo .
rustyrb component export . --out /tmp/spinner-contribution
```

In an app, load the bundle explicitly with `use_component :spinner, from: 'components/spinner'` inside `desktop`. A packaged upstream component can be referenced by name without a local import.

The version-1 activity contract is in the SDK's component_api.rs. Field controls retain their state and subscriptions, report user changes through the supplied callback, and must not report programmatic set_value as a user edit. validate runs before persistence. Activity renderers receive progress data and must not start work during rendering.

Add any Rust crates to the manifest dependencies map. Keep every exported file in files. Do not put credentials or application data in this bundle. Checking compiles and executes the component's native tests; use trusted source.

Export verifies the last check's source hashes and writes an upstream directory layout, verification receipt and PR.md. Review and complete that description before opening a draft PR. Export does not push or publish.
