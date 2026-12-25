import {
  BellRing, CalendarClock, Clock, DatabaseBackup, FileClock, FileKey, Image, KeyRound, LogIn, Mail, MessageSquareText, ShieldCheck, TrendingUp, Users,
} from 'lucide-react';
import type { ComponentType, SVGProps } from 'react';

type Icon = ComponentType<SVGProps<SVGSVGElement>>;
export type SectionId = 'users' | 'signup' | 'logins' | 'email' | 'push' | 'reports' | 'stocks' | 'ai' | 'photos' | 'backup' | 'audit' | 'keys' | 'certs' | 'time';

/** 依要做的事分四組。名稱在譯文 ui.admin.sections.<id>，說明在 ui.admin.about.<id>。 */
export const GROUPS: readonly { id: string; items: readonly { id: SectionId; icon: Icon }[] }[] = [
  { id: 'people', items: [{ id: 'users', icon: Users }, { id: 'signup', icon: ShieldCheck }, { id: 'logins', icon: LogIn }] },
  { id: 'service', items: [{ id: 'email', icon: Mail }, { id: 'push', icon: BellRing }, { id: 'reports', icon: CalendarClock }, { id: 'stocks', icon: TrendingUp }, { id: 'ai', icon: MessageSquareText }] },
  { id: 'data', items: [{ id: 'backup', icon: DatabaseBackup }, { id: 'photos', icon: Image }, { id: 'audit', icon: FileClock }] },
  { id: 'security', items: [{ id: 'keys', icon: KeyRound }, { id: 'certs', icon: FileKey }, { id: 'time', icon: Clock }] },
];

const IDS = GROUPS.flatMap((group) => group.items.map((item) => item.id));
export const ADMIN_PATH = '/settings/admin';
/** 網址的 ?tab=。沒有或看不懂時是首頁。 */
export const sectionFrom = (value: string | null) => IDS.find((id) => id === value) ?? null;
export const hrefOf = (id: string) => `${ADMIN_PATH}?tab=${id}`;
