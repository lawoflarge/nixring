// Count only public page visits and App Store clicks. Fictional call choices stay in the browser.
(() => {
  const link = document.querySelector('link[rel="canonical"]')
  if (!link) return
  const page = new URL(link.href)
  if (page.origin !== location.origin || page.pathname !== location.pathname) return
  if (['/support.html', '/privacy.html', '/terms.html'].includes(page.pathname)) return

  window.va = window.va || function () { (window.vaq = window.vaq || []).push(arguments) }
  window.va('beforeSend', event => {
    if (event.type !== 'pageview' && event.type !== 'event') return null
    const url = new URL(event.url, location.origin)
    if (url.origin !== page.origin || url.pathname !== page.pathname) return null
    return { type: event.type, url: page.origin + page.pathname }
  })
  document.addEventListener('click', event => {
    const badge = event.target.closest('a[data-aso-cta][href^="https://apps.apple.com/app/id6792562928?"]')
    if (!badge) return
    window.va('event', {
      name: 'appstore_click',
      data: { placement: badge.dataset.asoCta, page: page.pathname }
    })
  }, { capture: true, passive: true })

  const script = document.createElement('script')
  script.src = '/_vercel/insights/script.js'
  script.referrerPolicy = 'no-referrer'
  document.head.append(script)
})()
