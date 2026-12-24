# frozen_string_literal: true

module Termpresenter
  # Writes a deck as one HTML file that needs nothing else: for handing out after
  # the talk, or for printing to PDF, one slide per page.
  class Html
    TAGS = { strong: "strong", em: "em", strike: "s", code: "code" }.freeze
    TYPES = { "\x89PNG".b => "image/png", "GIF8".b => "image/gif", "\xFF\xD8\xFF".b => "image/jpeg" }.freeze
    ESCAPES = { "&" => "&amp;", "<" => "&lt;", ">" => "&gt;", '"' => "&quot;" }.freeze

    STYLE = <<~CSS
      :root { color-scheme: dark; --ink: #d5daf0; --paper: #1a1b26; --main: #7dcfff; --dim: #7a83ad; --mark: #e0af68; }
      * { box-sizing: border-box; }
      body { margin: 0; background: var(--paper); color: var(--ink); font: 3.2vmin/1.5 system-ui, "Noto Sans CJK JP", sans-serif; }
      section { min-height: 100vh; padding: 6vmin 8vmin; display: none; flex-direction: column; justify-content: center; }
      section.now { display: flex; }
      section.center { align-items: center; text-align: center; }
      h1, h2, h3, h4, h5, h6 { color: var(--main); line-height: 1.2; margin: 0 0 .6em; }
      h1 { font-size: 2.6em; } h2 { font-size: 2em; } h3 { font-size: 1.4em; }
      p, ul, blockquote, table, pre, figure { margin: 0 0 .8em; }
      .center p { font-size: 1.4em; }
      ul { list-style: none; padding: 0; }
      li { margin: .35em 0 .35em calc(1.4em * (var(--depth) + 1)); }
      li > i { color: var(--main); display: inline-block; min-width: 1.4em; margin-left: -1.4em; font-style: normal; }
      strong { color: var(--mark); } a { color: var(--main); }
      code, pre { font-family: ui-monospace, "Noto Sans Mono CJK JP", monospace; color: #9ece6a; }
      pre { border: 1px solid var(--dim); border-radius: .4em; padding: .7em 1em; overflow: auto; text-align: left; }
      pre b { color: #bb9af7; font-weight: normal; } pre i { color: var(--dim); font-style: normal; } pre u { color: var(--mark); text-decoration: none; }
      blockquote { border-left: .2em solid var(--dim); padding-left: 1em; }
      table { border-collapse: collapse; } th { color: var(--main); }
      td, th { padding: .25em .9em; border-bottom: 1px solid var(--dim); }
      figure { text-align: center; } img { max-width: 100%; max-height: 60vh; min-height: 30vh; object-fit: contain; }
      .columns { display: flex; gap: 2em; } .columns > div { flex: 1; min-width: 0; }
      .typed { font-size: 1.8em; white-space: pre-wrap; text-align: left; }
      .later { visibility: hidden; }
      nav { position: fixed; right: 1em; bottom: .6em; color: var(--dim); font-size: 14px; }
      @media print {
        @page { size: 297mm 167mm; margin: 0; }
        :root { color-scheme: light; --ink: #222; --paper: #fff; --main: #0b5c8a; --dim: #888; --mark: #a05a00; }
        section { display: flex; height: 100vh; min-height: 0; break-after: page; overflow: hidden; }
        section:last-of-type { break-after: auto; }
        .later { visibility: visible; } nav { display: none; } code, pre { color: #2d6a1f; } pre b { color: #7a3e9d; }
      }
    CSS

    SCRIPT = <<~JS
      const slides = [...document.querySelectorAll("section")], place = document.querySelector("nav");
      let at = 0, step = 0;
      const steps = i => Number(slides[i].dataset.steps);
      function show(i, s) {
        at = Math.min(Math.max(i, 0), slides.length - 1); step = s;
        slides.forEach((slide, n) => slide.classList.toggle("now", n === at));
        slides[at].querySelectorAll("[data-step]").forEach(e => e.classList.toggle("later", Number(e.dataset.step) > step));
        place.textContent = `${at + 1}/${slides.length}`;
        history.replaceState(null, "", `#${at + 1}`);
      }
      const next = () => step < steps(at) ? show(at, step + 1) : at < slides.length - 1 && show(at + 1, 0);
      const back = () => step > 0 ? show(at, step - 1) : at > 0 && show(at - 1, steps(at - 1));
      addEventListener("keydown", e => {
        if (e.ctrlKey || e.metaKey || e.altKey) return;
        if (["n", " ", "ArrowRight", "PageDown", "Enter"].includes(e.key)) next();
        else if (["p", "Backspace", "ArrowLeft", "PageUp"].includes(e.key)) back();
        else if (["g", "Home"].includes(e.key)) show(0, 0);
        else if (["G", "End"].includes(e.key)) show(slides.length - 1, 0);
        else return;
        e.preventDefault();
      });
      addEventListener("click", e => { if (!e.target.closest("a") && !String(getSelection())) e.clientX < innerWidth / 3 ? back() : next(); });
      show((parseInt(location.hash.slice(1)) || 1) - 1, 0);
    JS

    def initialize(deck)
      @deck = deck
    end

    def to_s
      <<~HTML
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width">
        <title>#{escape(@deck.title)}</title>
        <style>
        #{STYLE}</style>
        </head>
        <body>
        #{@deck.slides.map { |slide| section(slide) }.join("\n")}
        <nav></nav>
        <script>
        #{SCRIPT}</script>
        </body>
        </html>
      HTML
    end

    private

    # Speaker's notes stay out: this file is for the audience.
    def section(slide)
      %(<section#{' class="center"' if slide.centered?} data-steps="#{slide.steps}">\n#{blocks(slide.blocks)}\n</section>)
    end

    def blocks(list)
      list.chunk_while { |a, b| a.is_a?(Block::Item) && b.is_a?(Block::Item) }.map do |run|
        run.first.is_a?(Block::Item) ? "<ul>\n#{run.map { |item| block(item) }.join("\n")}\n</ul>" : block(run.first)
      end.join("\n")
    end

    def block(block)
      step = %( data-step="#{block.step}") if block.step.positive?
      case block
      when Block::Heading then "<h#{block.level}#{step}>#{inline(block.atoms)}</h#{block.level}>"
      when Block::Paragraph then "<p#{step}>#{inline(block.atoms)}</p>"
      when Block::Item then %(<li style="--depth:#{block.depth}"#{step}><i>#{escape(block.marker || "•")}</i>#{inline(block.atoms)}</li>)
      when Block::Quote then "<blockquote#{step}>#{inline(block.atoms)}</blockquote>"
      when Block::Code then "<pre#{step}>#{block.lines.map { |line| code(line, block.language) }.join("\n")}</pre>"
      when Block::Table then table(block, step)
      when Block::Figure then "<figure#{step}>#{image(block)}</figure>"
      when Block::Columns
        "<div class=\"columns\">#{block.columns.map { |column| "<div>\n#{blocks(column)}\n</div>" }.join("\n")}</div>"
      when Block::Rule then "<hr#{step}>"
      when Block::Verbatim then "<div class=\"typed\"#{step}>#{block.lines.map { |line| inline(line) }.join("\n")}</div>"
      end
    end

    def inline(atoms)
      atoms.chunk_while { |a, b| a.style == b.style && a.url == b.url }.map do |run|
        text = escape(run.map(&:char).join).gsub("\n", "<br>")
        tag = TAGS[run.first.style]
        text = "<#{tag}>#{text}</#{tag}>" if tag
        run.first.url ? %(<a href="#{escape(run.first.url)}">#{text}</a>) : text
      end.join
    end

    def code(line, language)
      tags = { keyword: "b", comment: "i", number: "u" }
      Text.segments(Highlighter.atoms(line, language)).map do |text, style|
        tag = tags[style]
        tag ? "<#{tag}>#{escape(text)}</#{tag}>" : escape(text)
      end.join
    end

    def table(block, step)
      rows = block.rows.each_with_index.map do |row, i|
        tag = i.zero? ? "th" : "td"
        cells = row.zip(block.aligns).map { |cell, align| %(<#{tag} style="text-align:#{align}">#{inline(cell)}</#{tag}>) }
        "<tr>#{cells.join}</tr>"
      end
      "<table#{step}>\n#{rows.join("\n")}\n</table>"
    end

    # Formats that every browser knows go in as they are, others as PNG.
    def image(block)
      bytes = File.binread(block.path)
      type = TYPES.find { |start, _| bytes.start_with?(start) }&.last
      bytes, type = [Image.load(block.path).png, "image/png"] unless type
      %(<img alt="#{escape(block.alt)}" src="data:#{type};base64,#{[bytes].pack("m0")}">)
    rescue SystemCallError, Error
      escape("[#{block.alt}]")
    end

    def escape(text)
      text.to_s.gsub(/[&<>"]/, ESCAPES)
    end
  end
end
