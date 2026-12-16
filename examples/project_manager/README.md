# Project Manager

[One task declaration](resource.rb) describes a first Project Manager
screen for three interfaces. The Work section has a title and project.
Tracking contains the assignee, status and numeric priority. Try sorting
the sample priorities 1, 2 and 10 and changing the assignee.

With the [resource generator](../../resources/README.md) installed:

```sh
rustyrb-resource new tasks --example projects
cd tasks
rustyrb-resource generate
```

Use the shared database instructions in the generator guide. This first
example keeps projects and assignees as text. Separate project and member
records, relationships and multi-screen navigation are future work.
