const url = new URL(location.href)
const supported = ['ru', 'en']
const pageLanguage = document.documentElement.dataset.locale
const requested = pageLanguage || url.searchParams.get('lang')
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
if (en && !pageLanguage) {
  document.querySelector('.showcase img').alt = 'FastPad window with the JSON editor'
  document.querySelector('meta[name="description"]').content = 'FastPad is a text editor for macOS that restores tabs, drafts and unsaved changes after a restart.'
  root.lang = 'en'
  for (const node of document.querySelectorAll('[data-en]')) node.textContent = node.dataset.en
  for (const link of document.querySelectorAll('.help')) link.href = link.href.replace('.ru.', '.en.')
  document.title = 'FastPad — a Mac text editor that remembers your drafts'
  document.querySelector('a[href*="support.apple.com"]').href = 'https://support.apple.com/en-us/102445'
  lang.textContent = 'RU'
  lang.lang = 'ru'
}
function setTheme(dark) {
  root.classList.toggle('dark', dark)
  theme.title = en ? (dark ? 'Light theme' : 'Dark theme') : (dark ? 'Светлая тема' : 'Темная тема')
  theme.setAttribute('aria-label', theme.title)
  url.searchParams.set('theme', dark ? 'dark' : 'light')
  const nextLanguage = en ? 'ru' : 'en'
  const target = new URL(root.hasAttribute('data-built') ? nextLanguage + '/' : '?lang=' + nextLanguage, document.baseURI)
  target.searchParams.set('theme', dark ? 'dark' : 'light')
  lang.href = target.href
}
setTheme((url.searchParams.get('theme') || (matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light')) === 'dark')
theme.onclick = () => {
  setTheme(!root.classList.contains('dark'))
  const current = new URL(location.href)
  current.searchParams.set('theme', url.searchParams.get('theme'))
  if (location.protocol.startsWith('http')) history.replaceState(null, '', current)
}

const stages = en ? [
  ['Order #4821 in an untitled FastPad tab', 'A customer was charged twice. You jot down the order number and quit without saving a file.', 'Restart your Mac and open FastPad. The draft is back, with the cursor on line 5.'],
  ['Quick Open finds the untitled draft by order number', 'Press ⌘P and type 4821.', 'FastPad searches the text of open tabs, including unnamed drafts.']
] : [
  ['Черновик заказа №4821 во вкладке без имени', 'У клиента дважды списали деньги. Записываем номер заказа и выходим из FastPad, не создавая файл.', 'После перезагрузки открываем FastPad. Черновик на месте, курсор в пятой строке.'],
  ['Быстрый переход нашел черновик без имени по номеру заказа', 'Нажимаем ⌘P и вводим 4821.', 'FastPad ищет по тексту открытых вкладок. Так можно найти даже черновик без имени.']
]
const buttons = document.querySelectorAll('.steps button')
const shot = document.querySelector('.shot')
let currentStage = 0
function show(index) {
  currentStage = index
  const [alt, first, second] = stages[index]
  buttons.forEach((button, i) => button.setAttribute('aria-pressed', i === index))
  document.querySelector('aside p').textContent = first
  document.querySelector('aside p:last-child').textContent = second
  const mode = root.classList.contains('dark') ? 'dark' : 'light'
  shot.src = language + '/' + mode + (index ? '-find' : '') + '.png'
  shot.alt = alt
}
buttons.forEach((button, i) => button.onclick = () => show(i))
theme.addEventListener('click', () => show(currentStage))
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
  const dmg = release.assets.find(asset => asset.name === name && asset.browser_download_url === expected)
  if (!dmg) return
  const size = Number.isSafeInteger(dmg.size) && dmg.size > 0
    ? ' · ' + (dmg.size / 1e6).toLocaleString(language, {maximumFractionDigits: 2}) + (en ? ' MB' : ' МБ')
    : ''
  document.querySelector('#download').href = expected
  document.querySelector('#changes').href = 'https://github.com/iposho/fastpad/releases/tag/' + release.tag_name
  document.querySelector('#version').textContent = version + ' · DMG' + size
}
loadDownload().catch(() => {})

const copyBrew = document.querySelector('#copy-brew')
const copyStatus = document.querySelector('.brew [role=status]')
copyBrew.title = en ? 'Copy Homebrew command' : 'Скопировать команду Homebrew'
copyBrew.setAttribute('aria-label', copyBrew.title)
let clearStatus
copyBrew.onclick = async () => {
  const code = copyBrew.querySelector('code')
  try {
    await navigator.clipboard.writeText(code.textContent)
    copyStatus.textContent = en ? 'Copied' : 'Скопировано'
  } catch {
    const range = document.createRange()
    range.selectNodeContents(code)
    const selection = getSelection()
    selection.removeAllRanges()
    selection.addRange(range)
    copyStatus.textContent = en ? 'Press ⌘C to copy' : 'Нажмите ⌘C'
  }
  clearTimeout(clearStatus)
  clearStatus = setTimeout(() => { copyStatus.textContent = '' }, 2200)
}

// Localized pages have a parent base URL for shared assets.
const firstLaunch = document.querySelector('.first-launch')
const gatekeeper = document.querySelector('#gatekeeper')
function revealInstallationHelp() {
  if (location.hash !== '#gatekeeper') return
  gatekeeper.open = true
  gatekeeper.scrollIntoView({block: 'start'})
}
firstLaunch.addEventListener('click', event => {
  if (event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) return
  event.preventDefault()
  location.hash = 'gatekeeper'
  revealInstallationHelp()
})
window.addEventListener('hashchange', revealInstallationHelp)
revealInstallationHelp()
