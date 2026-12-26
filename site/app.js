const url = new URL(location.href)
const supported = ['ru', 'en']
const requested = url.searchParams.get('lang')
const preferred = (navigator.languages || [navigator.language])
  .map(locale => locale.toLowerCase().split('-')[0])
  .find(language => supported.includes(language))
let saved
try { saved = localStorage.getItem('fastpad.lang') } catch {}
const language = [requested, saved, preferred].find(code => supported.includes(code)) || 'en'
const en = language === 'en'
const root = document.documentElement
const theme = document.querySelector('#theme')
const lang = document.querySelector('#lang')
lang.addEventListener('click', () => {
  try { localStorage.setItem('fastpad.lang', en ? 'ru' : 'en') } catch {}
})
if (en) {
  document.querySelector('.showcase img').alt = 'FastPad window with the JSON editor'
  document.querySelector('meta[name="description"]').content = 'FastPad is a text editor for macOS that restores tabs, drafts and unsaved changes after a restart.'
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

// The static link still opens the latest release if GitHub limits API requests.
async function loadDownload() {
  const response = await fetch('https://api.github.com/repos/iposho/fastpad/releases/latest', {
    cache: 'no-cache', credentials: 'omit'
  })
  if (!response.ok) return
  const release = await response.json()
  if (release.draft || release.prerelease || !/^v\d+\.\d+\.\d+$/.test(release.tag_name)) return
  const version = release.tag_name.slice(1)
  const name = 'FastPad-' + version + '.dmg'
  const expected = 'https://github.com/iposho/fastpad/releases/download/' + release.tag_name + '/' + name
  if (!release.assets.some(asset => asset.name === name && asset.browser_download_url === expected)) return
  document.querySelector('#download').href = expected
  document.querySelector('#version').textContent = ' · ' + version + ' · DMG'
}
loadDownload().catch(() => {})
