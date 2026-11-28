module MoneyHelper
  # Formats integer cents as Brazilian reais: 10_000 -> "R$ 100,00"; nil -> "R$ 0,00".
  def format_brl(cents)
    "R$ #{Event.format_price(cents)}"
  end
end
