# frozen_string_literal: true

module Termpresenter
  module Image
    # Binary PPM and PGM, the common language of image converters.
    module Pnm
      HEADER = /\A(P[56])(?:\s+|#[^\n]*\n)+(\d+)(?:\s+|#[^\n]*\n)+(\d+)(?:\s+|#[^\n]*\n)+(\d+)\s/n

      module_function

      def decode(bytes)
        match = HEADER.match(bytes) or raise Error, "unsupported PNM file"
        width, height, max = match.captures[1..].map(&:to_i)
        raise Error, "unsupported PNM depth" unless max == 255

        Bitmap.check_size(width, height)
        channels = match[1] == "P6" ? 3 : 1
        body = bytes.byteslice(match.end(0), width * height * channels)
        raise Error, "PNM ends early" if body.bytesize < width * height * channels

        data = if channels == 3
                 body.gsub(/.../mn) { |rgb| rgb << 255 }
               else
                 body.gsub(/./mn) { |v| (v * 3) << 255 }
               end
        Bitmap.new(width, height, data)
      end
    end
  end
end
