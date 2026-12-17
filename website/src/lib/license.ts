import text from './generated/LICENSE.txt?raw'

export const [title, notice, ...terms] = text.trim().split(/\r?\n\r?\n/)
export const copyright = notice.replace('Copyright (c)', '©')
