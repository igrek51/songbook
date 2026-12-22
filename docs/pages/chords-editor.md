# My Songs & Editor

Write your own songs, tweak existing catalog songs for your band, organize everything into folders, and sync across devices.

<div class="sb-screenshot-grid" markdown>

<figure markdown>
[![My Songs](./assets/screenshots/my-songs.png)](./assets/screenshots/my-songs.png)
<figcaption>My Songs with folders & Google Drive sync</figcaption>
</figure>

<figure markdown>
[![Song Editor](./assets/screenshots/editor.png)](./assets/screenshots/editor.png)
<figcaption>Built-in Song Editor</figcaption>
</figure>

</div>

## Managing Your Library (`My Songs`)

- **Folders & synced sorting**: Create, rename, or remove folders (e.g., *Campfire*, *Band Set*, *Originals*) right inside **My Songs**. Your preferred sort order is saved in settings and synced across devices.
- **Make editable copy**: Open any official catalog song's 3-dot menu and choose **Make editable copy** to customize chords or lyrics locally.
- **Import**: Import songs from `.txt`, `.cho`, `.pdf`, `.json`, or bulk `.zip` archives.
- **Bulk actions**: Enter multi-select mode to export selected songs as a `.zip` archive of `"Artist - Title.txt"` files or bulk-delete them.
- **Version history**: Every edit keeps a local revision snapshot so you can inspect diffs or restore an earlier draft.

## Using the Song Editor

Tap **New song** (or edit an existing song in **My Songs**) to open the editor:

- **Metadata bar**: Tap **Edit metadata >** on the compact bar at the top to edit **Title**, **Artist**, **Key**, **Capo**, **Tempo**, **Strumming pattern**, and **Folder** without wasting writing space.
- **Live Preview**: Toggle live preview anytime (including tapping chords to hear them on acoustic guitar and switching preview styles). On wide desktop screens, you can also hide the side preview pane with the **Hide preview** button whenever you want full-width editing.
- **Scrollable toolbar** (with left/right scroll arrows on desktop):
    - **Undo / Redo**: Step through edits safely.
    - **Tools**: Open chord transforms (transpose chords, convert notation, validate, clear chords, and more).
    - **Reformat**: Cleans redundant spaces and normalizes chord spacing in one tap.
    - **Detect & Inline**: Automatically detects chords written on separate lines above lyrics (such as copied web tabs) and merges them inline into `[brackets]` at the right syllables.
    - **`+ Tab`**: Insert a formatted guitar tab block.
    - **`[ ]`** & **`[`**: Wrap selected text or insert chord brackets and jump the cursor right inside.
    - **Cursor Left / Right**: Fine-tune cursor position one character at a time on touch screens.
    - **Select line**, **Duplicate**, **Delete**, **Copy**, **Paste**: Fast line and block editing without fighting mobile text handles.
    - **Quick chord chips**: Tap any chord already used in the song to insert it at the cursor without retyping.
- **Validation & format warning bar**: Appears cleanly below the text editor (staying visible above the mobile keyboard without shifting your lyrics) to highlight unclosed brackets, unrecognized chords, or separate "chords above lyrics" formatting that should be converted with **Detect & Inline**.

See [Chord Format Guide](./chord-format.md) for the exact syntax rules.
