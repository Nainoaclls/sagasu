# Shared by the CSV exports: a UTF-8 byte order mark so Excel reads Japanese names right, and cells written
# safely (a decimal without a trailing ".0", text that would start a formula prefixed so it stays text).
module CsvCells
  BOM = "﻿".freeze
  FORMULA_START = /\A[=+\-@\t\r]/

  private

  def safe(cell)
    text = cell.is_a?(BigDecimal) ? cell.to_s("F").sub(/\.0\z/, "") : cell
    text.is_a?(String) && text.match?(FORMULA_START) ? "'#{text}" : text
  end
end
