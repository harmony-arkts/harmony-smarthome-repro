/**
 * ID 生成工具：在已有同前缀 ID 的最大序号上加一，避免删除后再次新增时产生冲突
 */
export function nextId(prefix: string, existing: string[]): string {
  let max: number = 0;
  for (let i: number = 0; i < existing.length; i++) {
    let id: string = existing[i];
    if (id.startsWith(prefix)) {
      let n: number = Number.parseInt(id.slice(prefix.length));
      if (!Number.isNaN(n) && n > max) {
        max = n;
      }
    }
  }
  return prefix + (max + 1);
}
