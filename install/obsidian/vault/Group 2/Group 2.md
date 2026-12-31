---
generated: topic
---
Topics: [[Topic 3]], [[Topic 4]]

**New note** above the list makes a note that is already filed here.

```base
views:
  - type: table
    name: Notes
    filters:
      and:
        - category == "Group 2"
        - file.inFolder("Group 2")
    order: [file.name, topics, file.mtime]
    sort:
      - property: file.mtime
        direction: DESC
```
