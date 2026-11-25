---
name: new-project
description: Use when creating, initializing or starting a project *from scratch* (LICENSE file, source file header, UTF-8 encoding). Not for a file added to an existing project.
---

Creating a project *from scratch*. Does not apply to files added or modified in an existing project: those keep that project's own header and encoding.

1. Copy the license text to `LICENSE` at the project root. The license and the path of its source text come from the "License header" section of `~/.claude/CLAUDE.local.md`; if it is absent, ask. Default: CeCILL-B, copied from `~/LICENSE-CeCILL-B`. If the source file is missing, say so and stop creating the project.
2. Add at the top of every **new source file** (`.php`, `.js`, `.ts`, `.vue`, `.py`, `.rs`, etc.) a header in this format (CeCILL-B shown; for another license, swap the `@license` and "Governed by" lines):

   ```
   /**
    * This file is part of [PROJECT NAME].
    *
    * [PROJECT NAME] - [SHORT DESCRIPTION]
    *
    * @author    [FIRST LAST] <[EMAIL]>
    * @copyright [YEAR] [FIRST LAST]
    * @license   CeCILL-B Free Software License Agreement
    *
    * Governed by the CeCILL-B license under French law — http://www.cecill.info
    */
   ```

   The `@author` and `@copyright` lines (and the license lines, if not CeCILL-B) come from the "License header" section of `~/.claude/CLAUDE.local.md`. If they are absent, ask for them.
3. Encoding: **UTF-8 without BOM**, no mixing of encodings in a new project.
