module EventsHelper
  # Start date and time in the application time zone: "27/12/2026 às 20:00".
  def event_starts_at(time)
    l(time, format: "%d/%m/%Y às %H:%M") if time
  end
end
