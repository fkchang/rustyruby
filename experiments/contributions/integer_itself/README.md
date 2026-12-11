# integer itself

This is a working Integer#itself conversion-plugin seed. Replace the binding and fixture with the intended Ruby behavior. It is not an implementation of a feature inferred from its directory name.

Run `rustyrb feature check .`. The checker compares CRuby stdout with compiled native stdout. Add boundary and failure cases appropriate to the feature. Grammar/type-system changes still need a compiler patch and repository acceptance tests.

Try the plugin with `rustyrb run --plugin ./binding.rb ./example.rb`. After promotion the installed path is `rustyruby/features/integer_itself/binding`.

Run `rustyrb feature export . --out /tmp/integer_itself-contribution` for a reviewable upstream layout and PR description. Export does not push or publish.
