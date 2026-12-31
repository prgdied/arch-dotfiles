---
generated: topic
---
Topics: [[Topic 5]], [[Topic 6]]

**New note** above the list makes a note that is already filed here.

```base
views:
  - type: table
    name: Notes
    filters:
      and:
        - category == "Group 3"
        - file.inFolder("Group 3")
    order: [file.name, topics, file.mtime]
    sort:
      - property: file.mtime
        direction: DESC
```
