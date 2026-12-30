(async () => {
  const pick = location.search === '?pick'
  if (pick) document.documentElement.className = 'w'
  const { job } = pick ? await chrome.storage.session.get('job') : {}
  TakeItPanel.fill(document.getElementById('r').attachShadow({ mode: 'open' }), job, pick ? () => close() : null, true)
})()
