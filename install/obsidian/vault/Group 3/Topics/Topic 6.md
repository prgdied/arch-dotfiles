---
generated: topic
up: "[[Group 3]]"
---
**New note** above the list makes a note that is already filed here.

```base
views:
  - type: table
    name: Notes
    filters:
      and:
        - category == "Group 3"
        - file.inFolder("Group 3")
        - topics.contains(this.file)
    order: [file.name, topics, file.mtime]
    sort:
      - property: file.mtime
        direction: DESC
```
