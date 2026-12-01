# USER STORIES — Sphaera

> Status: **APPROVED** (2026-11-25). Amended 2026-12-01: web app added (platform rule, web mapping, and scenarios marked *(web)*).
> Single source of truth for requirements and acceptance criteria. Completion status lives only in each phase's VERIFICATION.md (see ROADMAP.md#traceability-matrix).

**Platform rule:** every scenario applies to **all three** apps, macOS, Windows and web (PRODUCT.md C-4), except that a scenario marked *(web)* applies only to the web app, and a scenario marked *(desktop)* only to the macOS and Windows apps. A story is done only when it has passed verification on every platform it applies to.

**Web mapping.** In the web app, desktop terms in the scenarios mean:

| Scenario says | Web app |
|---|---|
| the app, the window | one browser tab (or browser window) running the app |
| a menu item such as File › Open | the item of the same name in the app's own menu; its keyboard shortcut works where the browser lets the page handle it |
| the window title | the tab's title |
| the save dialog | the browser's save dialog where it offers one to pages. In browsers that don't, "Export as a download" replaces the US-15 scenarios that need a save dialog (export to a chosen location, cancel, cannot be written) |
| the folder (US-09) | a folder the user opened or dropped, or a set of photos opened or dropped together; see the *(web)* scenarios of US-09 |

**Shared vocabulary** (domain names in ARCHITECTURE.md use these terms):

- **photo**: an image file the user opens.
- **panorama**: a photo identified as an equirectangular 360° image.
- **partial panorama**: a panorama that covers less than the full sphere, as described by its GPano crop metadata.
- **view**: the current looking direction (**yaw**, **pitch**) and **field of view** (FOV).
- **default view**: yaw = the photo's initial heading (GPano `PoseHeadingDegrees` / `InitialViewHeadingDegrees` when present, otherwise the image centre), pitch = 0°, FOV = 75°.
- **folder sequence**: the supported photos in the same folder as the open photo, sorted by file name using natural (numeric-aware) order.

---

## US-01: Open a photo

As a user,
I want to open a 360° photo in the ways I normally open files,
So that I can view it without an import step.

### Scenario: Open from the File menu
    Given the app is running with no photo open
     When I choose File › Open and select a supported photo
     Then the photo is shown in the default view
      And the window title shows the photo's file name

### Scenario: Open by drag and drop
    Given the app window is visible
     When I drop a supported photo file onto the window
     Then that photo replaces any open photo and is shown in the default view

### Scenario: Empty state
    Given the app is running with no photo open
     Then the window shows a prompt to open or drop a photo

Tracked in: ROADMAP.md#traceability-matrix

## US-02: Look around by dragging

As a user,
I want to drag to turn my view,
So that I can look in any direction.

### Scenario: Dragging turns the view
    Given a panorama is open
     When I drag the pointer horizontally across the full width of the view
     Then the yaw changes by the current horizontal FOV
      And the scene moves with the pointer, as if I were grabbing it

### Scenario: Yaw wraps around
    Given a full panorama is open
     When I keep dragging horizontally in one direction
     Then the view turns continuously past 360° with no seam or stop

### Scenario: Pitch stops at straight up and straight down
    Given a full panorama is open
     When I drag vertically past the zenith or nadir
     Then the pitch stops at +90° or −90°
      And the view never flips upside down

### Scenario: Inertia after release
    Given I am dragging the view
     When I release the pointer while it is still moving
     Then the view keeps turning and slows to a stop within 1 second
     But if I release without moving, the view stops at once

Tracked in: ROADMAP.md#traceability-matrix

## US-03: Zoom

As a user,
I want to zoom in and out,
So that I can see details or take in more of the scene.

### Scenario: Zoom with scroll wheel or trackpad pinch
    Given a panorama is open
     When I scroll up or pinch out
     Then the FOV decreases (zooms in), centred on the view direction
     And when I scroll down or pinch in, the FOV increases (zooms out)

### Scenario: Zoom stays within limits
    Given a panorama is open
     When I zoom in or out as far as possible
     Then the FOV stays between 30° and 110°

Tracked in: ROADMAP.md#traceability-matrix

## US-04: Navigate with the keyboard

As a keyboard user,
I want to control the view without a pointer,
So that I can navigate comfortably and accessibly.

### Scenario: Arrow keys turn the view
    Given a panorama is open
     When I hold the Left, Right, Up or Down arrow key
     Then the view turns in that direction at a steady rate of 90° per second
      And pitch limits from US-02 still apply

### Scenario: Keys zoom the view
    Given a panorama is open
     When I press "+" or "−"
     Then the FOV decreases or increases by 10°, within the limits from US-03

Tracked in: ROADMAP.md#traceability-matrix

## US-05: Reset the view

As a user,
I want to return to the starting view,
So that I can reorient myself after getting lost.

### Scenario: Reset to the default view
    Given a panorama is open and I have changed yaw, pitch and FOV
     When I choose View › Reset View, press "0", or double-click the view
     Then the view returns to the default view

Tracked in: ROADMAP.md#traceability-matrix

## US-06: Detect panoramas automatically

As a user,
I want the app to know whether a photo is a 360° panorama,
So that ordinary photos are not wrapped onto a sphere.

### Scenario: Photo with GPano metadata
    Given a photo whose XMP GPano ProjectionType is "equirectangular"
     When I open it
     Then it is shown as a panorama

### Scenario: 2:1 photo without metadata
    Given a photo with no GPano metadata and an aspect ratio of 2:1 (±1%)
     When I open it
     Then it is shown as a panorama

### Scenario: Ordinary photo
    Given a photo that is neither marked as equirectangular nor 2:1
     When I open it
     Then it is shown flat, fitted to the window
      But I can still choose View › Show as Panorama to override the detection

Tracked in: ROADMAP.md#traceability-matrix

## US-07: View partial panoramas correctly

As a user with a camera or phone that captures less than a full sphere,
I want partial panoramas placed correctly,
So that they are not stretched into a full sphere.

### Scenario: Cropped panorama is placed by its metadata
    Given a panorama with GPano FullPanoWidthPixels, FullPanoHeightPixels and CroppedArea values
     When I open it
     Then the image covers only the region of the sphere those values describe
      And the area outside it is shown as a neutral background

### Scenario: View is limited to the covered area
    Given a partial panorama that covers less than 360° horizontally
     When I drag the view toward one edge
     Then the view stops at the edge of the covered area instead of showing empty background

Tracked in: ROADMAP.md#traceability-matrix

## US-08: View very large photos

As a user with a high-resolution camera,
I want large photos to open reliably and look sharp,
So that I can see all the detail I captured.

### Scenario: Photo larger than the GPU texture limit
    Given a 16384 × 8192 (or larger) panorama
     When I open it
     Then it is shown at full resolution when zoomed in
      And navigation stays smooth (see PRODUCT.md open question 3 for target)

### Scenario: Something is visible quickly
    Given a large panorama
     When I open it
     Then a lower-resolution preview appears first
      And it is replaced by the full-resolution image without changing the view

Tracked in: ROADMAP.md#traceability-matrix

## US-09: Browse photos in the same folder

As a user with many photos from one shoot,
I want to step through them without reopening files,
So that I can review a set quickly.

### Scenario: Next and previous
    Given a photo is open from a folder that contains other supported photos
     When I press Right-bracket / Page Down (next) or Left-bracket / Page Up (previous)
     Then the next or previous photo in the folder sequence is shown in its default view

### Scenario: Ends of the sequence
    Given the last photo in the folder sequence is open
     When I go to the next photo
     Then the first photo in the sequence is shown

### Scenario: Open a folder or several photos *(web)*
    Given the web app is open
     When I choose File › Open Folder… and pick a folder, or drop a folder or several photos onto the tab
     Then the first supported photo in folder-sequence order is shown in its default view
      And the folder sequence is those supported photos

### Scenario: A single photo has no sequence *(web)*
    Given I opened or dropped a single photo file
     Then next and previous are unavailable
      And the app says that opening its folder lets me browse the other photos

Tracked in: ROADMAP.md#traceability-matrix

## US-10: Full screen

As a user,
I want to view a photo full screen,
So that it fills my display.

### Scenario: Enter and leave full screen
    Given a photo is open
     When I choose View › Full Screen or press the platform's full-screen shortcut ("F" in the web app)
     Then the view fills the screen with no app chrome
     And when I press Escape, the window returns to its previous size
      But the view direction and FOV are unchanged

Tracked in: ROADMAP.md#traceability-matrix

## US-11: See photo information

As a user,
I want to see basic information about the photo,
So that I know what I am looking at.

### Scenario: Show information panel
    Given a photo is open
     When I choose View › Show Info
     Then a panel shows the file name, pixel dimensions, file size, capture date and camera model when present
      And whether it is shown as a panorama, partial panorama or flat photo

Tracked in: ROADMAP.md#traceability-matrix

## US-12: Clear errors for files that can't be shown

As a user,
I want to know why a file didn't open,
So that I'm not left with a blank window.

### Scenario: Unsupported or corrupt file
    Given any state of the app
     When I open a file that is not a supported photo or cannot be decoded
     Then a message names the file and says it could not be opened, and why
      And the previously open photo, if any, stays shown

Tracked in: ROADMAP.md#traceability-matrix

## US-13: Install without security warnings

As a user,
I want to install the app normally,
So that I can trust it and don't have to bypass OS warnings.

### Scenario: Install on macOS
    Given I have downloaded the macOS app
     When I open it for the first time
     Then macOS opens it without an "unidentified developer" or malware warning

### Scenario: Install on Windows
    Given I have downloaded the Windows installer
     When I run it
     Then Windows shows a verified publisher and no SmartScreen "unrecognized app" block

### Scenario: Open and install the web app *(web)*
    Given I go to the web app's address
     Then it loads over HTTPS with no browser security warning
      And I can install it from the browser as an app
      And once installed or loaded, it opens and shows photos with no network connection

Tracked in: ROADMAP.md#traceability-matrix

## US-14: View photos in multiple windows

As a user,
I want to open another photo without closing the current one,
So that I can view or compare several photos at once.

### Scenario: Open a photo in a new window
    Given a window is showing a photo
     When I choose File › Open and select a different supported photo
     Then the new photo opens in a new window in its default view
      And the first window still shows its photo with its view unchanged

### Scenario: Open an empty new window
    Given the app is running
     When I choose File › New Window
     Then a new window opens in the empty state from US-01

### Scenario: Windows are independent
    Given two windows are each showing a photo
     When I change the view, browse the folder sequence or enter full screen in one window
     Then the other window's photo and view are unchanged

### Scenario: Drag and drop targets one window
    Given two windows are open
     When I drop a supported photo onto one of them
     Then only that window's photo is replaced, as in US-01

### Scenario: Close one window
    Given two windows are each showing a photo
     When I close one window
     Then the other window stays open with its photo and view unchanged

Tracked in: ROADMAP.md#traceability-matrix

## US-15: Export the current view

As a user,
I want to save what I am looking at as a JPEG,
So that I can share or keep a regular photo of one part of the scene.

### Scenario: Export the view to a JPEG file
    Given a photo is open
     When I choose File › Export View… and pick a location in the save dialog
     Then a JPEG file is written there showing exactly the current view (yaw, pitch and FOV)
      And its pixel dimensions match the view's size on screen, at the display's full pixel density
      And it contains no app chrome, panels or overlays
      And the save dialog suggests the photo's file name with "-view.jpg" in place of its extension

### Scenario: The original photo is untouched
    Given a photo is open
     When I export the view
     Then the open photo's file is not modified (PRODUCT.md C-6)
      And the view direction and FOV are unchanged

### Scenario: Export as a download *(web)*
    Given a photo is open in a browser that offers no save dialog to pages
     When I choose File › Export View…
     Then the JPEG described in "Export the view to a JPEG file" is downloaded
      And its file name is the photo's file name with "-view.jpg" in place of its extension

### Scenario: Cancel the export
    Given the save dialog for File › Export View… is showing
     When I cancel it
     Then no file is written and the view is unchanged

### Scenario: Export cannot be written
    Given a photo is open
     When I export the view to a location that cannot be written
     Then a message names the file and says it could not be saved, and why

### Scenario: Nothing to export
    Given the app is running with no photo open
     Then File › Export View… is unavailable

Tracked in: ROADMAP.md#traceability-matrix
