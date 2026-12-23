import { apiGet } from '@/lib/clientApi';
import { useApiData } from './useApiData';

type SessionRole = { isAdmin: boolean; isSuperAdmin: boolean };

async function loadRole(): Promise<SessionRole> {
  const { user } = await apiGet('/api/auth/me');
  return { isAdmin: user?.isAdmin === true, isSuperAdmin: user?.isSuperAdmin === true };
}

/** 登入者的管理權限，只決定畫面顯示什麼。真正的權限檢查在每一支管理 API。 */
export function useSessionRole() {
  return useApiData(loadRole);
}
