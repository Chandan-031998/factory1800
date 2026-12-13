export const grievanceCategories = ['Order or delivery','Product quality','Return or refund','Payment','Privacy','Other']
export const grievanceDate = (date: string) => new Intl.DateTimeFormat('en-IN', {
  dateStyle: 'medium', timeStyle: 'short', timeZone: 'Asia/Kolkata',
}).format(new Date(date))

