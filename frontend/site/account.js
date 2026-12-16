const webOrigin = 'https://web.leddraw.com'

// 只有正式官网可以读取网页版会话所对应的显示信息。
if (location.origin === 'https://leddraw.com') initAccount()

function initAccount() {
  const login = document.querySelector('#site-login')
  const account = document.querySelector('#site-account')
  const toggle = document.querySelector('#account-toggle')
  const panel = document.querySelector('#account-panel')
  const username = document.querySelector('#account-username')
  const initial = document.querySelector('#account-initial')
  const avatar = document.querySelector('#account-avatar')
  const signOut = document.querySelector('#account-sign-out')
  const error = document.querySelector('#account-error')

  const frame = document.createElement('iframe')
  frame.hidden = true
  frame.title = '屏构账号状态'
  frame.src = webOrigin + '/account-session'
  let avatarUrl
  let logoutTimer

  function send(type) {
    frame.contentWindow?.postMessage({ type }, webOrigin)
  }

  function setExpanded(expanded) {
    panel.hidden = !expanded
    toggle.setAttribute('aria-expanded', String(expanded))
  }

  function finishSignOut(failed) {
    clearTimeout(logoutTimer)
    signOut.disabled = false
    signOut.textContent = '退出登录'
    error.textContent = failed ? '退出失败，请重试。' : ''
    error.hidden = !failed
  }

  function showAccount(user) {
    const hadFocus = account.contains(document.activeElement)
    const loginFocused = document.activeElement === login
    login.hidden = Boolean(user)
    account.hidden = !user

    if (avatarUrl) URL.revokeObjectURL(avatarUrl)
    avatar.hidden = true
    avatar.removeAttribute('src')
    avatarUrl = undefined

    if (!user) {
      finishSignOut(false)
      setExpanded(false)
      username.textContent = ''
      initial.textContent = ''
      if (hadFocus) login.focus()
      return
    }

    username.textContent = user.username
    initial.textContent = Array.from(user.username)[0]?.toUpperCase() ?? ''
    if (user.avatar instanceof Blob && user.avatar.type === 'image/png') {
      avatarUrl = URL.createObjectURL(user.avatar)
      avatar.src = avatarUrl
    }
    if (loginFocused) toggle.focus()
  }

  avatar.addEventListener('load', () => { avatar.hidden = false })
  avatar.addEventListener('error', () => { avatar.hidden = true })
  window.addEventListener('message', event => {
    if (event.origin !== webOrigin || event.source !== frame.contentWindow) return
    if (event.data?.type === 'leddraw:account-state') {
      const user = event.data.user
      showAccount(typeof user?.username === 'string' && user.username ? user : null)
    } else if (event.data?.type === 'leddraw:sign-out-done') {
      finishSignOut(event.data.failed === true)
    }
  })
  const refresh = () => send('leddraw:read-account')
  frame.addEventListener('load', refresh)
  window.addEventListener('pageshow', event => { if (event.persisted) refresh() })
  document.addEventListener('visibilitychange', () => { if (!document.hidden) refresh() })
  document.body.append(frame)

  toggle.addEventListener('click', () => setExpanded(panel.hidden))
  document.addEventListener('click', event => {
    if (!account.contains(event.target)) setExpanded(false)
  })
  account.addEventListener('focusout', event => {
    if (event.relatedTarget && !account.contains(event.relatedTarget)) setExpanded(false)
  })
  account.addEventListener('keydown', event => {
    if (event.key === 'Escape' && !panel.hidden) {
      event.preventDefault()
      setExpanded(false)
      toggle.focus()
    }
  })
  signOut.addEventListener('click', () => {
    if (signOut.disabled) return
    toggle.focus()
    signOut.disabled = true
    signOut.textContent = '正在退出…'
    error.hidden = true
    logoutTimer = setTimeout(() => finishSignOut(true), 30_000)
    send('leddraw:sign-out')
  })
}
