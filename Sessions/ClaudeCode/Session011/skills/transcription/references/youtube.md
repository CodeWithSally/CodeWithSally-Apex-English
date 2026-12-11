# YouTube videos and playlists

The non-Zoom source path: given a YouTube URL (single video or playlist), prefer
captions over an audio download and save clean transcripts as markdown.

### 1. Check which caption tracks exist

```bash
yt-dlp --list-subs --skip-download "<youtube-url>"
```

Prefer an uploaded (manual) English track over auto-captions. Watch for videos whose
auto-captions were generated in the wrong language (listed as e.g. `es-orig` for an
English talk): their "en" track is a machine translation of misheard speech. Transcribe
the audio for those instead (step 2b).

### 2a. Download captions

```bash
yt-dlp --write-auto-sub --write-sub --sub-lang en --sub-format vtt --skip-download \
  --output "<scratch>/yt-transcripts/%(title)s [%(id)s].%(ext)s" \
  "<youtube-url>"
```

Using `%(id)s` in the filename lets you match each VTT file back to its video URL later.
For **playlists**, this downloads VTT files for all videos in one pass. A video with no
captions is skipped without error.

### 2b. For videos without usable captions, download audio and transcribe

```bash
yt-dlp -x --audio-format mp3 \
  --output "<scratch>/yt-transcripts/%(title)s [%(id)s].%(ext)s" \
  "<video-url>"
~/.claude/skills/transcription/scripts/transcribe.sh <audio-file>
```

If YouTube rate-limits caption downloads (HTTP 429), the audio route works too.

### 3. Convert VTT to clean text

Strip timing codes and deduplicate the rolling caption lines:

```bash
python3 ~/.claude/skills/transcription/scripts/vtt-to-text.py "file.en.vtt" "file.txt"
```

### 4. Save the transcripts

The user will specify (or you should ask for) the target folder.

**Filename:** `<Video Title>.md`. Build the source URL from the `[<id>]` suffix.

```markdown
Source: https://www.youtube.com/watch?v=<VIDEO_ID>

<transcript text>
```

Always include the `Source:` line first.

### 5. Report completion

- Number of videos processed
- How many used captions vs. Whisper
- List of files created with their paths
