import { useCallback, useEffect, useRef, useState } from 'react';

type ApiDataState<T> = { data: T | null; error: unknown; loading: boolean };

/**
 * 讀取一份 API 資料。`load` 改變或呼叫 reload 時重新讀取，期間保留原本的畫面；
 * 失敗時清掉舊資料，避免把上一個月或上一次的數字當成目前的結果。
 */
export function useApiData<T>(load: () => Promise<T>): ApiDataState<T> & { reload: () => void } {
  const [state, setState] = useState<ApiDataState<T>>({ data: null, error: null, loading: true });
  const request = useRef(0);

  const reload = useCallback(() => {
    const current = ++request.current;
    setState((previous) => ({ data: previous.data, error: null, loading: true }));
    load().then(
      (data) => { if (current === request.current) setState({ data, error: null, loading: false }); },
      (error: unknown) => { if (current === request.current) setState({ data: null, error, loading: false }); },
    );
  }, [load]);

  useEffect(() => {
    reload();
    return () => { request.current += 1; };
  }, [reload]);

  return { ...state, reload };
}
