// 映射 @renderer/store —— musicSdk 只读取这几个字段。
// 原样取自 ll music testing/lx-adapter/shims/renderer-store.mjs。
export const apiSource = { value: 'kg' };
export const userApi = { apis: {}, status: false, message: '' };
export const proxy = { enable: false, host: '', port: '', envProxy: null };
