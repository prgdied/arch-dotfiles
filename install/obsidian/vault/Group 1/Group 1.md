---
generated: topic
---
Topics: [[Topic 1]], [[Topic 2]]

**New note** above the list makes a note that is already filed here.

```base
views:
  - type: table
    name: Notes
    filters:
      and:
        - category == "Group 1"
        - file.inFolder("Group 1")
    order: [file.name, topics, file.mtime]
    sort:
      - property: file.mtime
        direction: DESC
```
