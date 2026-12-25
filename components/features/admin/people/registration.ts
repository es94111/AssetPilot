/** 名單的寫法：一行一個，也接受逗號、分號、空白分開，和伺服器相同。 */
export const parseList = (text: string) => [...new Set(text.split(/[\s,;]+/).map((item) => item.trim().toLowerCase()).filter(Boolean))];

const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/, DOMAIN = /^\*@[a-z0-9.-]+\.[a-z]{2,}$/;
/** 伺服器會默默略過看不懂的信箱，所以存之前先挑出來。 */
export const wrongEmails = (list: readonly string[]) => list.filter((item) => !(item.startsWith('*') ? DOMAIN : EMAIL).test(item));

const IPV4 = /^(25[0-5]|2[0-4]\d|1?\d?\d)(\.(25[0-5]|2[0-4]\d|1?\d?\d)){3}$/;
/** 只比對完整的位址，網段寫了也不會生效。寫錯的會讓所有管理員都進不來。 */
export const wrongIps = (list: readonly string[]) => list.filter((item) => !IPV4.test(item) && !(item.includes(':') && /^[0-9a-f:.]+$/.test(item)));

/** 存好之後，現在這個人會不會進不來。不知道自己的位址時當成會。 */
export const locksOut = (list: readonly string[], mine: string) => list.length > 0 && !list.includes(mine.toLowerCase());
