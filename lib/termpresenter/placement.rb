# frozen_string_literal: true

module Termpresenter
  # A real picture on the screen. It takes the place of a style in a line, on a
  # blank string as wide as the picture; the rows below it are left blank.
  Placement = Struct.new(:picture, :cols, :rows, :label) do
    def bytes
      picture.bytes(cols, rows)
    end
  end
end
