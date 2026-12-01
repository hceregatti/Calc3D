import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import { applyAccent, loadAccent } from './accent'
import { App } from './App'
import { applyTheme, loadTheme, useApp } from './store'
import './styles.css'
import './design-system.css'

applyTheme(loadTheme())
applyAccent(loadAccent())

// Pede ao navegador para não apagar os dados locais sob pressão de espaço.
navigator.storage?.persist?.().catch(() => {})
useApp.getState().cleanupImages()

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <App />
  </StrictMode>,
)
