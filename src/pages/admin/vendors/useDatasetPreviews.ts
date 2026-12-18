import { useEffect, useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { useAuth } from '../../../context/AuthContext'
import { datasetKey, previewFreshTime, vendorDatasets } from '../../../services/vendorDatasets'

export function useDatasetPreviews(ids: string[], element: HTMLDivElement | null) {
  const { user } = useAuth()
  const [visible, setVisible] = useState(false)
  useEffect(() => {
    if (visible || !element) return
    const observer = new IntersectionObserver(entries => {
      if (entries.some(entry => entry.isIntersecting)) {
        setVisible(true)
        observer.disconnect()
      }
    }, { rootMargin: '200px' })
    observer.observe(element)
    return () => observer.disconnect()
  }, [element, visible])
  return useQuery({
    queryKey: [...datasetKey, 'previews', user?.id, ids], queryFn: () => vendorDatasets.previews(ids),
    enabled: Boolean(user) && visible && ids.length > 0, staleTime: previewFreshTime, gcTime: previewFreshTime, retry: false,
  })
}
