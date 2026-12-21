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

- **Folders**: Create, rename, or remove folders (e.g., *Campfire*, *Band Set*, *Originals*) right inside **My Songs**.
- **Make editable copy**: Open any official catalog song's 3-dot menu and choose **Make editable copy** to customize chords or lyrics locally.
- **Import**: Import songs from `.txt`, `.cho`, `.pdf`, `.json`, or bulk `.zip` archives.
- **Bulk actions**: Enter multi-select mode to export selected songs as a `.zip` archive of `"Artist - Title.txt"` files or bulk-delete them.
- **Version history**: Every edit keeps a local revision snapshot so you can inspect diffs or restore an earlier draft.

## Using the Song Editor

Tap **New song** (or edit an existing song in **My Songs**) to open the editor:

- **Metadata bar**: Tap **Edit** on the compact metadata bar at the top to edit **Title**, **Artist**, **Key**, **Capo**, **Tempo**, **Strumming pattern**, and **Folder** without wasting writing space.
- **Live Preview**: Tap the eye icon to preview how your song looks (including tapping chords to hear them on acoustic guitar).
- **Quick toolbar**:
    - **`[]`**: Inserts chord brackets and places the cursor right inside them so you can type the chord immediately.
    - **Undo / Redo**: Step through edits safely.
    - **Detect & Inline**: Automatically detects chords written above lyrics (like tabs from Ultimate Guitar) and merges them inline into `[brackets]` at the right syllables.
    - **Quick chord chips**: Tap any chord already used in the song to insert it at the cursor without retyping.
- **Tools menu**:
    - **Reformat & Validate**: Cleans redundant spaces and checks for unclosed brackets or invalid chord names.
    - **Convert notation**: Converts chords from German, Dutch, Solfege, etc. into your active notation.
    - **AI Chord Helper / AI Composer**: Generates a ready-to-paste prompt for your favorite AI assistant to compose chords from scratch (by title & artist) or fix/format existing lyrics and chords cleanly in Songbook format.

See [Chord Format Guide](./chord-format.md) for the exact syntax rules.
