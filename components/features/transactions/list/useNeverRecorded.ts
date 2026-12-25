import { useEffect, useState } from 'react';
import { apiGet } from '@/lib/clientApi';

/**
 * 這個月是空的時候，整本帳是不是也還沒記過任何一筆。null 是還不知道。
 * revision 是清單第幾次讀到的，重新讀過就再確認一次，這段時間先照上次的答案。讀不到時當成記過。
 */
export function useNeverRecorded(emptyMonth: boolean, revision: number): boolean | null {
  const [never, setNever] = useState<boolean | null>(null);
  useEffect(() => {
    if (!emptyMonth) return;
    let current = true;
    apiGet('/api/transactions?limit=1').then(
      (reply) => { if (current) setNever(Number(reply.total) === 0); },
      () => { if (current) setNever(false); },
    );
    return () => { current = false; };
  }, [emptyMonth, revision]);
  return never;
}
