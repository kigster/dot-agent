# frozen_string_literal: true

# The contrast ratio of WCAG 2, for specs that check colours can be read.
module WcagContrast
  # @param one [String] "#rrggbb"
  # @param other [String] "#rrggbb"
  # @return [Float] from 1 to 21; AA asks for 4.5
  def contrast(one, other)
    darker, lighter = [one, other].map { luminance(it) }.sort
    (lighter + 0.05) / (darker + 0.05)
  end

  private

  # @param hex [String]
  # @return [Float]
  def luminance(hex)
    hex.scan(/\h\h/).map { it.hex / 255.0 }.map { it <= 0.04045 ? it / 12.92 : ((it + 0.055) / 1.055)**2.4 }
       .zip([0.2126, 0.7152, 0.0722]).sum { |channel, weight| channel * weight }
  end
end
