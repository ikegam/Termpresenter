# frozen_string_literal: true

require "test_helper"

class ImageTest < Minitest::Test
  include Helpers

  def png(width, height, depth, type, rows, extra: "")
    chunk = ->(name, body) { [body.bytesize].pack("N") + name + body + [Zlib.crc32(name + body)].pack("N") }
    Image::Png::SIGNATURE + chunk.call("IHDR", [width, height, depth, type, 0, 0, 0].pack("NNC5")) + extra +
      chunk.call("IDAT", Zlib.deflate(rows)) + chunk.call("IEND", "")
  end

  def pixels(image)
    image.data.unpack("C*").each_slice(4).to_a
  end

  def test_png_filters
    rows = [0, 10, 20, 30, 1, 10, 10, 10, 2, 1, 1, 1, 3, 5, 5, 5, 4, 1, 1, 1].pack("C*")
    image = Image.decode(png(3, 5, 8, 0, rows))
    assert_equal [10, 20, 30, 10, 20, 30, 11, 21, 31, 10, 20, 30, 11, 21, 31], pixels(image).map(&:first)
  end

  def test_png_bits
    assert_equal [255, 0, 255], pixels(Image.decode(png(3, 1, 1, 0, [0, 0b10100000].pack("C*")))).map(&:first)
  end

  def test_damaged_files_raise_our_error
    good = png(3, 1, 8, 0, [0, 1, 2, 3].pack("C*"))
    assert_raises(Error) { Image.decode(good.byteslice(0, 45)) }
    assert_raises(Error) { Image.decode(png(3, 9, 8, 0, "\0\1\2\3".b)) }
    assert_raises(Error) { Image.decode(png(99_999, 99_999, 8, 0, "".b)) }
    assert_raises(Error) { Image.decode(png(1, 1, 8, 0, "\0".b * 5_000_000)) }
    assert_raises(Error) { Image.decode("GIF89a".b) }
    assert_nil Image.decode("hello".b)
  end

  def test_gif
    gif = "GIF89a\x02\x00\x01\x00\x80\x00\x00\xFF\x00\x00\x00\x00\xFF,\x00\x00\x00\x00\x02\x00\x01\x00\x00\x02\x02\x44\x0A\x00;".b
    assert_equal [[255, 0, 0, 255], [0, 0, 255, 255]], pixels(Image.decode(gif))
  end

  def test_png_round_trip
    data = Random.new(1).bytes(5 * 4 * 4)
    assert_equal data, Image::Png.decode(Image::Png.encode(Image::Bitmap.new(5, 4, data))).data
  end

  def test_sixel
    assert_equal "\eP0;1;0q\"1;1;5;2#0;2;0;0;0#251;2;100;100;100#251!4A$#0!4@\e\\",
                 Image::Sixel.encode([[[0, 0, 0]] * 4 + [nil], [[255, 255, 255]] * 4 + [nil]]).sub(/#0!4@\$#251!4A/, "#251!4A$#0!4@")
  end

  def test_pnm
    assert_equal [[1, 2, 3, 255], [10, 5, 6, 255]], pixels(Image.decode("P6\n# c\n2 1\n255\n\x01\x02\x03\x0A\x05\x06".b))
  end

  def test_sample_averages
    image = Image::Bitmap.new(2, 1, [0, 0, 0, 255, 200, 100, 50, 255].pack("C*"))
    assert_equal [[[100, 50, 25, 255]]], image.sample(1, 1)
  end
end
