# frozen_string_literal: true

# TermPresenter: presentations inside a terminal, in plain Ruby.
module Termpresenter
  # Anything the user can fix: a bad path, a broken font, an unreadable image.
  class Error < StandardError; end
end

require_relative "termpresenter/version"
require_relative "termpresenter/text"
require_relative "termpresenter/font/cff"
require_relative "termpresenter/font/glyf"
require_relative "termpresenter/font/sfnt"
require_relative "termpresenter/font/rasterizer"
require_relative "termpresenter/font/finder"
require_relative "termpresenter/font/font_set"
require_relative "termpresenter/image/bitmap"
require_relative "termpresenter/image/png"
require_relative "termpresenter/image/gif"
require_relative "termpresenter/image/pnm"
require_relative "termpresenter/image/sixel"
require_relative "termpresenter/image/loader"
require_relative "termpresenter/mosaic"
require_relative "termpresenter/theme"
require_relative "termpresenter/capabilities"
require_relative "termpresenter/big_text"
require_relative "termpresenter/picture"
require_relative "termpresenter/placement"
require_relative "termpresenter/highlighter"
require_relative "termpresenter/inline"
require_relative "termpresenter/slide"
require_relative "termpresenter/markdown"
require_relative "termpresenter/plain_text"
require_relative "termpresenter/deck"
require_relative "termpresenter/layout"
require_relative "termpresenter/html"
require_relative "termpresenter/term/screen"
require_relative "termpresenter/term/keyboard"
require_relative "termpresenter/term/terminal"
require_relative "termpresenter/session"
require_relative "termpresenter/shell_command"
require_relative "termpresenter/app"
require_relative "termpresenter/notes_app"
require_relative "termpresenter/cli"
