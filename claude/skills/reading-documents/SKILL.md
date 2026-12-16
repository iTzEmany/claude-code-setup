---
name: reading-documents
description: Read office and other text documents (.docx, .pptx, .xlsx, .xls, .msg, .epub, .html, long text-only .pdf) by converting them to Markdown with markitdown first. Use whenever a task needs the content of such a file.
---

# Reading documents

`Read` cannot open `.docx`, `.pptx`, `.xlsx`, `.xls` or `.msg`. Convert first:

```
markitdown <file> > <scratchpad>/<name>.md
```

Then read the `.md` (with `offset`/`limit` if long). For a short file, read the stdout directly.

- PDF: `Read` handles it natively (layout, figures, scans). Use markitdown only for long text-only PDFs, where plain text costs far fewer tokens.
- Images and audio: not markitdown. Images: `Read`. Audio: `~/.local/share/trascrivi/trascrivi.sh <file>` (local).
- Installed with document extras only (`uv tool install 'markitdown[docx,pptx,xlsx,xls,pdf,outlook]'`): no image captioning, OCR or audio transcription, nothing leaves the machine. Scanned PDFs give empty text: use `Read`.
- Missing command: tell the user the install line above; do not install it yourself.
- Delete the converted `.md` when done (`~/.claude/scripts/cleanup.sh via <path>`).
