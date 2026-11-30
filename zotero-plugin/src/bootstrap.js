/* Reprise Bridge：在 Zotero 内置 HTTP 服务（端口 23119）上注册两个端点
 *   GET  /reprise/tabs                 ->  [{ title, key, parentKey, selected, loaded }]
 *   POST /reprise/close  {"key": K}    ->  { closed: n }   关掉 key（附件或文献条目）对应的阅读标签
 * key 是附件（PDF）的 key，parentKey 是文献条目的 key。
 * 注意：init 必须恰好声明 1 个参数，Zotero 才按“返回 [status, type, body]”的新式接口处理。
 */
const ENDPOINT = "/reprise/tabs";
const CLOSE_ENDPOINT = "/reprise/close";

// Zotero 的 server 不会自己加 Content-Length，客户端会一直等到超时；这里显式给出长度并关闭连接
function respond(status, type, body) {
  const bytes = new TextEncoder().encode(body).length;
  return [status, { "Content-Type": type, "Content-Length": String(bytes), "Connection": "close" }, body];
}

function TabsEndpoint() {}
TabsEndpoint.prototype = {
  supportedMethods: ["GET"],
  supportedDataTypes: ["application/json"],
  permitBookmarklet: false,
  init: function (options) {
    try {
      const out = [];
      const wins = Zotero.getMainWindows ? Zotero.getMainWindows() : [Zotero.getMainWindow()];
      for (const win of wins) {
        const ZT = win && win.Zotero_Tabs;
        const tabs = ZT && (ZT._tabs || ZT.tabs);
        if (!tabs) continue;
        for (const t of tabs) {
          // 从上次会话恢复、还没点开过的标签类型是 reader-unloaded，同样算“开着”
          if ((t.type !== "reader" && t.type !== "reader-unloaded") || !t.data) continue;
          const item = Zotero.Items.get(t.data.itemID);
          let parentKey = null;
          if (item && item.parentItemID) {
            const parent = Zotero.Items.get(item.parentItemID);
            parentKey = parent ? parent.key : null;
          }
          out.push({
            title: t.title,
            key: item ? item.key : null,
            parentKey,
            selected: t.id === ZT.selectedID,
            loaded: t.type === "reader",
          });
        }
      }
      return respond(200, "application/json", JSON.stringify(out));
    } catch (e) {
      return respond(500, "text/plain", "Reprise Bridge error: " + (e && e.message ? e.message : String(e)));
    }
  },
};

function CloseEndpoint() {}
CloseEndpoint.prototype = {
  supportedMethods: ["POST", "GET"],
  supportedDataTypes: ["application/json"],
  permitBookmarklet: false,
  init: function (options) {
    try {
      const key = (options.data && options.data.key) || (options.query && options.query.key);
      if (!key) return respond(400, "text/plain", "missing key");
      let closed = 0;
      const wins = Zotero.getMainWindows ? Zotero.getMainWindows() : [Zotero.getMainWindow()];
      for (const win of wins) {
        const ZT = win && win.Zotero_Tabs;
        const tabs = ZT && (ZT._tabs || ZT.tabs);
        if (!tabs) continue;
        const ids = [];
        for (const t of tabs) {
          if ((t.type !== "reader" && t.type !== "reader-unloaded") || !t.data) continue;
          const item = Zotero.Items.get(t.data.itemID);
          if (!item) continue;
          const parent = item.parentItemID ? Zotero.Items.get(item.parentItemID) : null;
          if (item.key === key || (parent && parent.key === key)) ids.push(t.id);
        }
        for (const id of ids) { ZT.close(id); closed++; }
      }
      return respond(200, "application/json", JSON.stringify({ closed }));
    } catch (e) {
      return respond(500, "text/plain", "Reprise Bridge error: " + (e && e.message ? e.message : String(e)));
    }
  },
};

function startup() {
  Zotero.Server.Endpoints[ENDPOINT] = TabsEndpoint;
  Zotero.Server.Endpoints[CLOSE_ENDPOINT] = CloseEndpoint;
}
function shutdown() {
  delete Zotero.Server.Endpoints[ENDPOINT];
  delete Zotero.Server.Endpoints[CLOSE_ENDPOINT];
}
function install() {}
function uninstall() {}
