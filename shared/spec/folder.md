# Folder sequence spec

> Shared by all apps. ViewerCore (Swift), Viewer.Core (C#) and the web core (TypeScript) implement exactly this behaviour; the `FolderReader` adapters only list the folder. A change here is made **before** any implementation and is reflected in `shared/fixtures/core-cases/folder.json` (ARCHITECTURE.md §4).
> Requirements come from USER-STORIES.md US-09 and the "folder sequence" definition there.

## 1. Members

The adapter lists the folder that holds the open photo and reports, for each entry, its **name** and whether it is a **regular file** (after following symbolic links). The core keeps an entry when all of these hold:

- it is a regular file (not a folder, package or broken link);
- its name does not start with `.` (hidden on macOS, and the AppleDouble `._` files that some drives leave behind);
- its extension, compared case-insensitively, is one of `jpg`, `jpeg`, `png`, `heic`, `heif`.

The photo that was opened is **always** a member, even if it fails the extension rule (a photo dropped with an unusual extension that still decoded). It is placed by the same sort as everyone else.

The list is the same on every platform. A member that a platform can't decode (HEIC on Windows without the HEIF extension, or in a browser other than Safari) fails when reached, with the US-12 message; it is not filtered out in advance.

**Web.** A page can't list the folder of a file it was given, so the web adapter reports the entries of what the user opened (USER-STORIES.md US-09 *(web)*):

- **A folder** (File › Open Folder…, or a dropped folder): its direct children only. Files in subfolders are not entries, although the browser hands them over too (`webkitdirectory` lists them recursively). The browser lists files only, so every entry is a regular file.
- **Several files** opened or dropped together: those files, as if they were the children of one folder.
- **A single file**: no folder sequence (US-09 "A single photo has no sequence").

There is no "photo that was opened" in the first two cases: the sequence starts at its first member in the order of §2. The membership rules above apply unchanged, so a dropped `.txt` is not a member.

## 2. Order: natural sort

Names are compared after Unicode **NFC** normalisation (macOS can report decomposed names). Each name, extension included, is split into **chunks**: maximal runs of ASCII digits `0`–`9`, and maximal runs of anything else.

Two names compare chunk by chunk, left to right:

1. **Digits vs digits:** compare as whole numbers of any length. Strip leading zeros, then the shorter run is smaller; equal lengths compare digit by digit. No overflow is possible.
2. **Text vs text:** compare Unicode scalar values one by one, with ASCII `A`–`Z` folded to `a`–`z`. Nothing else is folded, so every core agrees without locale data.
3. **Digits vs text:** the digit chunk comes first.
4. If one name runs out of chunks first while all chunks so far are equal, it comes first.

If the names are still equal (for example `a01.jpg` and `a1.jpg`, or `A.jpg` and `a.jpg`), the tie is broken by comparing the NFC names by Unicode scalar values, with no folding. Two different names never compare equal, so the order is total and stable.

This is deliberately not Finder's or Explorer's sort, which depend on locale and differ from each other. It matches them for the common cases: `IMG_2.jpg` before `IMG_10.jpg`, and case not mattering.

## 3. Stepping (US-09)

With n members and the open photo at index i:

```
next     = (i + 1) mod n
previous = (i − 1 + n) mod n
```

- Wraps at both ends ("Ends of the sequence").
- With n = 1, next and previous do nothing.
- The photo reached is opened in **its** default view (camera.md §3), with detection run afresh (detection.md).

## 4. Lifetime

- The folder is read when a photo is opened by File › Open or drop (US-01), and the sequence is then kept while browsing. Stepping does not re-read the folder; it is not watched for changes.
- If the photo stepped to fails to open (missing, damaged, unsupported), the US-12 message is shown, the previous photo **stays shown**, and the sequence position **still moves** to the failed member. The next step therefore moves past it instead of retrying it.
- If the folder can't be listed, the sequence holds only the opened photo (n = 1).

## 5. Worked examples

Normative. `shared/fixtures/core-cases/folder.json` carries these and more.

| Case | Input | Result |
|---|---|---|
| numbers by value | `IMG_10.jpg`, `IMG_2.jpg`, `IMG_1.jpg` | `IMG_1.jpg`, `IMG_2.jpg`, `IMG_10.jpg` |
| case ignored | `b.jpg`, `A.jpg`, `c.JPG` | `A.jpg`, `b.jpg`, `c.JPG` |
| leading zeros tie-break | `a1.jpg`, `a01.jpg`, `a001.jpg` | `a001.jpg`, `a01.jpg`, `a1.jpg` |
| digits before text | `x.jpg`, `1.jpg` | `1.jpg`, `x.jpg` |
| members only | `a.jpg`, `.b.jpg`, `notes.txt`, `c.png` (folder), `d.HEIC` | `a.jpg`, `d.HEIC` |
| next wraps | `[a, b, c]`, at `c`, next | `a` |
| previous wraps | `[a, b, c]`, at `a`, previous | `c` |
| single photo | `[a]`, at `a`, next | `a` (nothing happens) |
