module MoneyHelper
  # Formats an amount in cents as Brazilian reais: 10_000 -> "R$ 100,00".
  def format_brl(cents)
    "R$ #{Event.format_price(cents)}"
  end
end
