const indiaDate = new Intl.DateTimeFormat('en-CA', { timeZone:'Asia/Kolkata',year:'numeric',month:'2-digit',day:'2-digit' })

export function reportDate(date: Date) {
  return indiaDate.format(date)
}

export function reportPeriod(from: string, to: string) {
  const start = new Date(`${from}T00:00:00+05:30`)
  const end = new Date(`${to}T00:00:00+05:30`)
  return { from:start.toISOString(), to:new Date(end.getTime()+86_400_000).toISOString() }
}
