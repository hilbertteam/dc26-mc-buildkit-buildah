fetch('/api/health')
  .then(r => r.json())
  .then(data => {
    document.getElementById('status').textContent =
      'Backend: ' + data.status + ' | версия: ' + (data.version || 'n/a');
  })
  .catch(() => {
    document.getElementById('status').textContent = 'Frontend OK (backend недоступен)';
  });
