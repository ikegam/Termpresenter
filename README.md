# TermPresenter

Presentations inside a terminal, in letters large enough for the back row.
Write slides in Markdown and show them locally, over SSH or on a bare console.

It is plain Ruby (3.2 or later) with no gems to install. Fonts, PNG and GIF are
read by TermPresenter itself.

## Start

```sh
gem install termpresenter
tmptr                    # shows the sample
tmptr talk.md            # shows yours
```

Or from the source:

```sh
git clone https://github.com/ikegam/Termpresenter.git
cd Termpresenter
./bin/tmptr
```

Press `?` for the keys and `q` to quit. `tmptr --help` lists the options.

Large letters need a TrueType or OpenType font on the machine that runs `tmptr`;
for Japanese, Noto Sans CJK or IPA Gothic will do. Choose another with `--font`.
JPEG, WebP and other formats need ImageMagick, djpeg or ffmpeg.

## Slides

````markdown
---
title: My talk
time: 20
---

# A line of --- starts the next slide

---

## Text is as large as fits

- **strong**, *emphasis*, `code`

<!-- pause -->

- this appears at the next key press

<!-- Any other comment is a note for the speaker. -->

---

![shown where pictures cannot be](picture.png)
````

To put things side by side, start each column with `<!-- column -->`. Below them,
`<!-- /columns -->` returns to the full width.

Lists, quotes, tables and code blocks work too. The front matter is optional and
takes `title`, `time` (minutes), `theme`, `mode`, `images`, `font`, `light` and
`incremental` (list items appear one by one).

A directory works as well: its `.md`, `.txt` and image files are shown in the
order of their names. In a `.txt` file, one file is one slide and spaces count.

Slides reload when you save them.

## Pictures

| Terminal | What you see |
|---|---|
| Under X, Wayland or macOS, with the kitty protocol or Sixel | the picture |
| Under X, Wayland or macOS, without them | the picture in coloured blocks |
| Framebuffer console, serial terminal | its comment, `![comment](file)` |

Over SSH, `TERM` tells the two kinds apart. If the guess is wrong, use
`--images kitty`, `sixel`, `blocks` or `text`.

## Speaking

- `tmptr --notes talk.md` in a second terminal of the same machine follows the
  talk and shows the notes, the next slide and the time.
- `c` runs a command in a window, `!` on the full terminal.
- `x` runs the `sh` block on the slide, after asking.

## Afterwards

```sh
tmptr --html talk.md > talk.html
```

The file holds everything, pictures included, but not your notes. Print it from
the browser to get a PDF with one slide per page.

## Development

```sh
bundle install
bundle exec rake
```

## License

MIT. See [LICENSE.txt](LICENSE.txt).
