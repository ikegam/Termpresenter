# frozen_string_literal: true

require "open3"

module Termpresenter
  # Reading pictures from files.
  module Image
    EXTENSIONS = %w[.png .gif .jpg .jpeg .webp .bmp .svg .tif .tiff .avif .ppm .pgm].freeze

    # PNG, GIF and PNM are decoded here; anything else goes through whichever
    # converter is installed. Paths are absolute, so none can look like an option.
    CONVERTERS = [
      ["magick", "%s[0]", "-auto-orient", "-resize", "1600x1600>", "png:-"],
      ["convert", "%s[0]", "-auto-orient", "-resize", "1600x1600>", "png:-"],
      ["djpeg", "-ppm", "%s"],
      ["jpegtopnm", "%s"],
      ["ffmpeg", "-v", "error", "-i", "%s", "-frames:v", "1", "-f", "image2pipe", "-c:v", "png", "-"]
    ].freeze

    module_function

    def load(path)
      path = File.expand_path(path)
      bytes = File.binread(path)
      decode(bytes) || convert(path) ||
        raise(Error, "cannot decode #{File.basename(path)} (install ImageMagick, libjpeg or ffmpeg)")
    rescue SystemCallError => e
      raise Error, "cannot read image: #{e.message}"
    end

    # nil when the format is not one of ours.
    def decode(bytes)
      case bytes
      when /\A\x89PNG/n then Png.decode(bytes).tap { |image| image.png = bytes }
      when /\AGIF8/n then Gif.decode(bytes)
      when /\AP[56]\s/n then Pnm.decode(bytes)
      end
    end

    def convert(path)
      CONVERTERS.each do |command|
        out, status = Open3.capture2(*command.map { |part| part.sub("%s") { path } }, err: File::NULL, binmode: true)
        next unless status.success?

        image = decode(out)
        return image if image
      rescue SystemCallError, Error
        next
      end
      nil
    end
  end
end
