/** 檔案還沒傳完就斷線或被拒絕。伺服器收不到完整的內容，一定什麼都沒有做。 */
export class UploadCut extends Error {}

/** 資料包和整站備份的上限，和伺服器相同。超過的不用傳完才知道。 */
export const MAX_UPLOAD = 200 * 1024 * 1024;

/**
 * 上傳檔案。fetch 斷線時不知道檔案有沒有傳完，只能說「不確定」，所以用 XMLHttpRequest。
 * 沒傳完時丟出 UploadCut，傳完了才斷線的丟出 TypeError，和 fetch 相同。
 */
export function sendFile(url: string, body: Blob | FormData, headers: Record<string, string> = {}): Promise<Response> {
  return new Promise((resolve, reject) => {
    const request = new XMLHttpRequest();
    let sent = false;
    request.upload.onload = () => { sent = true; };
    request.onload = () => {
      const { status } = request;
      resolve(new Response(status === 204 ? null : request.response, { status, headers: { 'Content-Type': request.getResponseHeader('Content-Type') ?? '' } }));
    };
    request.onerror = request.onabort = request.ontimeout = () => reject(sent ? new TypeError('伺服器沒有回應') : new UploadCut());
    request.open('POST', url);
    request.withCredentials = true;
    request.responseType = 'blob';
    for (const [name, value] of Object.entries(headers)) request.setRequestHeader(name, value);
    request.send(body);
  });
}
