import DefaultTheme from 'vitepress/theme'
import type { Theme } from 'vitepress'
import './style.css'

declare global {
  interface Window {
    goatcounter?: { count?: (vars: { path: string }) => void }
  }
}

export default {
  extends: DefaultTheme,
  enhanceApp({ router }) {
    if (typeof window === 'undefined') return
    // GoatCounter counts the first page itself; later pages load without a reload.
    let last = location.pathname
    router.onAfterRouteChanged = (href) => {
      const path = new URL(href, location.origin).pathname
      if (path === last) return
      last = path
      window.goatcounter?.count?.({ path })
    }
  },
} satisfies Theme
