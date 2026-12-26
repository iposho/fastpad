const url = new URL(location.href)
const en = url.searchParams.get('lang') === 'en'
const root = document.documentElement
const theme = document.querySelector('#theme')
const lang = document.querySelector('#lang')
if (en) {
  root.lang = 'en'
  for (const node of document.querySelectorAll('[data-en]')) node.textContent = node.dataset.en
  for (const link of document.querySelectorAll('.help')) link.href = link.href.replace('.ru.', '.en.')
  document.title = 'FastPad for Mac'
  lang.textContent = 'RU'
  lang.lang = 'ru'
}
function setTheme(dark) {
  root.classList.toggle('dark', dark)
  theme.title = en ? (dark ? 'Light theme' : 'Dark theme') : (dark ? 'Светлая тема' : 'Темная тема')
  theme.setAttribute('aria-label', theme.title)
  url.searchParams.set('theme', dark ? 'dark' : 'light')
  url.searchParams.set('lang', en ? 'ru' : 'en')
  lang.href = url.href
}
setTheme((url.searchParams.get('theme') || (matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light')) === 'dark')
theme.onclick = () => {
  setTheme(!root.classList.contains('dark'))
  const current = new URL(location.href)
  current.searchParams.set('theme', url.searchParams.get('theme'))
  if (location.protocol.startsWith('http')) history.replaceState(null, '', current)
}

const stages = en ? [
  ['Untitled', 'Your list doesn’t have a file name yet.', 'Quit FastPad. The draft stays on your Mac.'],
  ['Untitled', 'Open FastPad after a restart. All three tabs are back.', 'The cursor is still right after “mint”.'],
  ['Cottage.txt', 'Press ⌘S and choose a name and folder.', 'Drag Cottage.txt from Finder into an email.']
] : [
  ['Без имени', 'Список дел пока без имени.', 'Выходите из FastPad. Список останется на Маке.'],
  ['Без имени', 'Откройте FastPad после перезагрузки. Все три вкладки на месте.', 'Курсор остался после слова «мяту».'],
  ['Дача.txt', 'Нажмите ⌘S, выберите имя и папку.', 'Перетащите «Дача.txt» из Finder в письмо.']
]
const buttons = document.querySelectorAll('.steps button')
function show(index) {
  const [name, first, second] = stages[index]
  buttons.forEach((button, i) => button.setAttribute('aria-pressed', i === index))
  document.querySelector('#name').textContent = name
  document.querySelector('aside p').textContent = first
  document.querySelector('aside p:last-child').textContent = second
  document.querySelector('.editor').dataset.stage = index
}
buttons.forEach((button, i) => button.onclick = () => show(i))
show(0)
