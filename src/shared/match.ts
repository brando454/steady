export type RankedName = { id: string; name: string; score: number };

export function normalizeName(value: string): string {
  return value
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, " ")
    .trim()
    .replace(/ +/g, " ");
}

function tokens(value: string): string[] {
  return normalizeName(value).split(" ").filter(Boolean);
}

function levenshtein(left: string, right: string): number {
  const rows = left.length + 1;
  const cols = right.length + 1;
  const grid = Array.from({ length: rows }, () => Array<number>(cols).fill(0));
  for (let row = 0; row < rows; row += 1) grid[row][0] = row;
  for (let col = 0; col < cols; col += 1) grid[0][col] = col;
  for (let row = 1; row < rows; row += 1) {
    for (let col = 1; col < cols; col += 1) {
      const cost = left[row - 1] === right[col - 1] ? 0 : 1;
      grid[row][col] = Math.min(grid[row - 1][col] + 1, grid[row][col - 1] + 1, grid[row - 1][col - 1] + cost);
    }
  }
  return grid[left.length][right.length];
}

function tokenClose(query: string[], name: string[]): boolean {
  if (!query.length || query.length !== name.length) return false;
  return query.every((token) => name.some((word) => word === token || levenshtein(word, token) <= 1));
}

/** Higher is closer. Zero means it should not be suggested. */
export function scoreName(query: string, name: string): number {
  const left = normalizeName(query);
  const right = normalizeName(name);
  if (!left || !right) return 0;
  if (left === right) return 100;
  const queryTokens = tokens(query);
  const nameTokens = tokens(name);
  if (queryTokens.length === nameTokens.length && queryTokens.every((token, index) => token === nameTokens[index])) return 100;
  if (queryTokens.length === nameTokens.length && queryTokens.every((token) => nameTokens.includes(token))) return 96;
  if (tokenClose(queryTokens, nameTokens)) return 90;
  if (right.startsWith(left) || left.startsWith(right)) return 86;
  if (right.includes(left) || left.includes(right)) return 80;
  const distance = levenshtein(left, right);
  const limit = left.length <= 8 ? 1 : 2;
  if (distance <= limit) return 84;
  const hits = queryTokens.filter((token) => nameTokens.some((word) => word.startsWith(token) || token.startsWith(word) || levenshtein(word, token) <= 1)).length;
  if (queryTokens.length && hits === queryTokens.length) return 70;
  if (hits >= 2) return 50;
  return 0;
}

export function rankNames(query: string, catalog: { id: string; name: string }[]): RankedName[] {
  return catalog
    .map((item) => ({ ...item, score: scoreName(query, item.name) }))
    .filter((item) => item.score > 0)
    .sort((a, b) => b.score - a.score || a.name.localeCompare(b.name));
}

/**
 * One existing exercise that is close enough to reuse.
 * A tie stays unset so the caller can ask which one, instead of creating or merging.
 */
export function nearDuplicate(ranked: RankedName[]): RankedName | "tie" | null {
  const close = ranked.filter((item) => item.score >= 84);
  if (!close.length) return null;
  const [best, second] = close;
  if (!second || best.score >= second.score + 10) return best;
  return "tie";
}
