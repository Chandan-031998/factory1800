import React from 'react'
import ReactDOM from 'react-dom/client'
import { BrowserRouter } from 'react-router-dom'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import App from './App'
import { seedStorefront } from './features/seo/bootstrap'
import { AuthProvider } from './context/AuthContext'
import './styles/fonts.css'
import './styles/index.css'

const queryClient=new QueryClient({defaultOptions:{queries:{retry:2,refetchOnWindowFocus:false}}})
const snapshot = document.getElementById('storefront-initial-data')
if (snapshot?.textContent) {
  seedStorefront(queryClient,snapshot.textContent,window.location.pathname)
  snapshot.remove()
}
ReactDOM.createRoot(document.getElementById('root')!).render(
  <React.StrictMode><QueryClientProvider client={queryClient}><BrowserRouter><AuthProvider><App /></AuthProvider></BrowserRouter></QueryClientProvider></React.StrictMode>,
)
