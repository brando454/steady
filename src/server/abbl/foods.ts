import { HttpError } from "../util";
import { INGREDIENT_UNITS, round1, type IngredientUnit, type Nutrients } from "./nutrients";

export type FoodServing = {
  label: string;
  grams: number | null;
  quantity: number | null;
  unit: IngredientUnit | null;
  /** Set for a milliliter or fluid-ounce serving. Fluid ounces are already converted. */
  ml?: number;
};

export type FoodHit = {
  id: string;
  name: string;
  source: "usda" | "open_food_facts" | "spoonacular";
  restaurant?: string;
  per100g: Nutrients | null;
  serving: { label: string | null; grams: number | null; ml?: number };
  servings: FoodServing[];
  perServing: Nutrients | null;
};

type FetchLike = typeof fetch;

function num(value: unknown): number | null {
  if (value == null || value === "") return null;
  const parsed = typeof value === "number" ? value : Number(value);
  if (!Number.isFinite(parsed) || parsed < 0) return null;
  return parsed;
}

function nutrients(kcal: number | null, protein: number | null, carbs: number | null, fat: number | null, fiber: number | null): Nutrients | null {
  if (kcal == null || protein == null || carbs == null || fat == null) return null;
  return { kcal: round1(kcal), protein_g: round1(protein), carbs_g: round1(carbs), fat_g: round1(fat), fiber_g: fiber == null ? null : round1(fiber) };
}

function scale(base: Nutrients, factor: number): Nutrients {
  return {
    kcal: round1(base.kcal * factor),
    protein_g: round1(base.protein_g * factor),
    carbs_g: round1(base.carbs_g * factor),
    fat_g: round1(base.fat_g * factor),
    fiber_g: base.fiber_g == null ? null : round1(base.fiber_g * factor),
  };
}

function pair(amount: Nutrients, grams: number | null, amountIsPer100g: boolean): { per100g: Nutrients | null; perServing: Nutrients | null } {
  if (amountIsPer100g) {
    return { per100g: amount, perServing: grams ? scale(amount, grams / 100) : null };
  }
  return { per100g: grams ? scale(amount, 100 / grams) : null, perServing: amount };
}

function usdaValue(food: Record<string, unknown>, ids: number[]): number | null {
  const list = Array.isArray(food.foodNutrients) ? food.foodNutrients : [];
  for (const item of list) {
    if (!item || typeof item !== "object") continue;
    const row = item as Record<string, unknown>;
    const id = Number(row.nutrientId ?? (row.nutrient as { id?: number } | undefined)?.id);
    if (!ids.includes(id)) continue;
    return num(row.value ?? row.amount);
  }
  return null;
}

/** Search rows are per 100 g. Kilojoules are converted, and a per-serving label calorie is scaled when that is all we have. */
function usdaKcalPer100g(food: Record<string, unknown>, measure: number | null): number | null {
  const list = Array.isArray(food.foodNutrients) ? food.foodNutrients : [];
  let kcal: number | null = null;
  let kilojoules: number | null = null;
  for (const item of list) {
    if (!item || typeof item !== "object") continue;
    const row = item as Record<string, unknown>;
    const nutrient = row.nutrient as { id?: number; number?: string; name?: string } | undefined;
    const id = Number(row.nutrientId ?? nutrient?.id);
    const number = String(row.nutrientNumber ?? nutrient?.number ?? "");
    const unit = String(row.unitName ?? "").toLowerCase();
    const name = String(row.nutrientName ?? nutrient?.name ?? "").toLowerCase();
    const value = num(row.value ?? row.amount);
    if (value == null) continue;
    const energy = id === 1008 || id === 1062 || id === 2047 || id === 2048 || number === "208" || number === "268" || name === "energy" || name.startsWith("energy");
    if (!energy) continue;
    const isKj = unit === "kj" || unit.includes("kj") || id === 1062 || number === "268";
    if (isKj) {
      if (kilojoules == null) kilojoules = value;
    } else if (kcal == null) {
      kcal = value;
    }
  }
  if (kcal != null) return kcal;
  if (kilojoules != null) return kilojoules / 4.184;
  const label = food.labelNutrients as { calories?: { value?: unknown } } | undefined;
  const perServing = num(label?.calories?.value);
  if (perServing != null && measure) return (perServing * 100) / measure;
  return null;
}

function usdaMeasure(food: Record<string, unknown>): { grams: number | null; ml: number | null } {
  const household = typeof food.householdServingFullText === "string" ? food.householdServingFullText : null;
  if (household) {
    const fromLabel = parsePackageSize(household);
    if (fromLabel.grams != null || fromLabel.ml != null) return fromLabel;
  }
  if (food.servingSize != null && String(food.servingSizeUnit ?? "").trim()) {
    const fromSize = parsePackageSize(`${food.servingSize} ${food.servingSizeUnit}`);
    if (fromSize.grams != null || fromSize.ml != null) return fromSize;
  }
  return { grams: null, ml: null };
}

const UNIT_WORDS: Record<string, IngredientUnit> = {
  g: "g",
  gram: "g",
  grams: "g",
  oz: "oz",
  ounce: "oz",
  ounces: "oz",
  cup: "cup",
  cups: "cup",
  tbsp: "tbsp",
  tablespoon: "tbsp",
  tablespoons: "tbsp",
  tsp: "tsp",
  teaspoon: "tsp",
  teaspoons: "tsp",
  piece: "piece",
  pieces: "piece",
  item: "piece",
  items: "piece",
};

function namedUnit(value: string): IngredientUnit | null {
  const unit = value.trim().toLowerCase().replace(/\.$/, "");
  return (INGREDIENT_UNITS as readonly string[]).includes(UNIT_WORDS[unit] ?? "") ? (UNIT_WORDS[unit] as IngredientUnit) : null;
}

function amountOf(text: string): number | null {
  const fraction = text.match(/^(\d+)\s*\/\s*(\d+)$/);
  if (fraction) {
    const whole = Number(fraction[1]);
    const part = Number(fraction[2]);
    return part === 0 ? null : whole / part;
  }
  return num(text);
}

/** "2 tbsp" or "1/2 cup" from a household label. */
export function parseServingLabel(label: string): { quantity: number | null; unit: IngredientUnit | null } {
  const match = label.trim().toLowerCase().match(/^(\d+\s*\/\s*\d+|\d+(?:\.\d+)?)\s+([a-z]+)\b/);
  if (!match) return { quantity: null, unit: null };
  return { quantity: amountOf(match[1]), unit: namedUnit(match[2]) };
}

function servingGrams(size: unknown, unit: unknown): number | null {
  const amount = num(size);
  if (amount == null || amount <= 0) return null;
  const label = String(unit ?? "g").trim().toLowerCase();
  if (label === "g" || label === "grm" || label === "gram" || label === "grams" || label === "ml") return amount;
  if (label === "oz" || label === "ounce" || label === "ounces") return round1(amount * 28.3495);
  return null;
}

const FL_OZ_ML = 29.5735;

function measureIn(text: string): { grams: number | null; ml: number | null } | null {
  const lower = text.toLowerCase();
  const fluid = lower.match(/(\d+(?:\.\d+)?)\s*fl\.?\s*oz\b/);
  if (fluid) {
    const ounces = num(fluid[1]);
    if (ounces == null || ounces <= 0) return null;
    return { grams: null, ml: Math.round(ounces * FL_OZ_ML) };
  }
  const metric = lower.match(/(\d+(?:\.\d+)?)\s*(ml|g|grm|gram|grams)\b/);
  if (metric) {
    const amount = num(metric[1]);
    if (amount == null || amount <= 0) return null;
    if (metric[2] === "ml") return { grams: null, ml: round1(amount) };
    return { grams: round1(amount), ml: null };
  }
  const ounces = lower.match(/(\d+(?:\.\d+)?)\s*(oz|ounce|ounces)\b/);
  if (ounces) {
    const amount = num(ounces[1]);
    if (amount == null || amount <= 0) return null;
    return { grams: servingGrams(amount, "oz"), ml: null };
  }
  return null;
}

/** Weight inside a package label. "1 serving (33 g)" is 33 g, not 1 serving. */
export function parsePackageSize(text: string): { grams: number | null; ml: number | null } {
  const source = text.trim();
  for (const match of source.matchAll(/\(([^)]*)\)/g)) {
    const found = measureIn(match[1] ?? "");
    if (found) return found;
  }
  const direct = measureIn(source);
  if (direct) return direct;
  const amount = source.match(/[\d.]+/)?.[0];
  const unit = source.match(/[a-zA-Z]+/)?.[0] ?? "g";
  return { grams: amount ? servingGrams(amount, unit) : null, ml: null };
}

function servingEntry(label: string, grams: number | null, quantity: number | null, unit: IngredientUnit | null, ml: number | null = null): FoodServing | null {
  const text = label.trim();
  if (!text && grams == null && ml == null) return null;
  const entry: FoodServing = { label: text || (grams != null ? `${grams} g` : `${ml} ml`), grams, quantity, unit };
  if (ml != null) entry.ml = ml;
  return entry;
}

function sizedServing(label: string | null, grams: number | null, ml: number | null): FoodHit["serving"] {
  const serving: FoodHit["serving"] = { label, grams };
  if (ml != null) serving.ml = ml;
  return serving;
}

function usdaServings(food: Record<string, unknown>, household: string | null, grams: number | null, ml: number | null): FoodServing[] {
  const servings: FoodServing[] = [];
  const seen = new Set<string>();
  const add = (entry: FoodServing | null) => {
    if (!entry) return;
    const key = `${entry.label}|${entry.grams ?? ""}|${entry.ml ?? ""}|${entry.unit ?? ""}`;
    if (seen.has(key)) return;
    seen.add(key);
    servings.push(entry);
  };
  if (household) {
    const parsed = parseServingLabel(household);
    const fromLabel = parsePackageSize(household);
    const entryGrams = fromLabel.grams ?? (fromLabel.ml == null ? grams : null);
    const entryMl = fromLabel.ml ?? (fromLabel.grams == null ? ml : null);
    add(servingEntry(household, entryGrams, parsed.quantity, parsed.unit, entryMl));
  }
  const lists = [food.foodMeasures, food.foodPortions].filter(Array.isArray) as unknown[][];
  for (const list of lists) {
    for (const item of list) {
      if (!item || typeof item !== "object") continue;
      const measure = item as Record<string, unknown>;
      const unitRecord = measure.measureUnit as { name?: string; abbreviation?: string } | undefined;
      const unitName = String(measure.measureUnitAbbreviation ?? measure.measureUnitName ?? unitRecord?.abbreviation ?? unitRecord?.name ?? "");
      const text = String(measure.disseminationText ?? measure.modifier ?? measure.portionDescription ?? "").trim();
      const parsed = text ? parseServingLabel(text) : { quantity: null, unit: namedUnit(unitName) };
      const weight = num(measure.gramWeight ?? measure.gram_weight);
      add(servingEntry(text || (parsed.quantity && parsed.unit ? `${parsed.quantity} ${parsed.unit}` : unitName), weight, parsed.quantity, parsed.unit ?? namedUnit(unitName)));
    }
  }
  return servings;
}

export function parseUsdaFoods(payload: unknown): FoodHit[] {
  const foods = payload && typeof payload === "object" && Array.isArray((payload as { foods?: unknown }).foods)
    ? (payload as { foods: unknown[] }).foods
    : [];
  const hits: FoodHit[] = [];
  for (const item of foods) {
    if (!item || typeof item !== "object") continue;
    const food = item as Record<string, unknown>;
    const size = usdaMeasure(food);
    const measure = size.grams ?? size.ml;
    const kcal = usdaKcalPer100g(food, measure);
    const protein = usdaValue(food, [1003]);
    const carbs = usdaValue(food, [1005]);
    const fat = usdaValue(food, [1004]);
    const fiber = usdaValue(food, [1079]);
    const parsed = nutrients(kcal, protein, carbs, fat, fiber);
    if (!parsed || food.fdcId == null) continue;
    const paired = pair(parsed, measure, true);
    const description = [food.brandName, food.description].filter((part) => typeof part === "string" && part.trim()).join(" ");
    const household = typeof food.householdServingFullText === "string" ? food.householdServingFullText : null;
    const servings = usdaServings(food, household, size.grams, size.ml);
    const grams = size.grams ?? (size.ml == null ? servings[0]?.grams ?? null : null);
    const ml = size.ml ?? (size.grams == null ? servings[0]?.ml ?? null : null);
    hits.push({
      id: `usda:${food.fdcId}`,
      name: description || "Food",
      source: "usda",
      per100g: paired.per100g,
      serving: sizedServing(household ?? (grams != null ? `${grams} g` : ml != null ? `${ml} ml` : servings[0]?.label ?? null), grams, ml),
      servings,
      perServing: paired.perServing,
    });
  }
  return hits;
}

function offKcalPer100g(nutriments: Record<string, unknown>, measure: number | null): number | null {
  const kcal = num(nutriments["energy-kcal_100g"]);
  if (kcal != null) return kcal;
  const kilojoules = num(nutriments["energy-kj_100g"]);
  if (kilojoules != null) return kilojoules / 4.184;
  const perServing = num(nutriments["energy-kcal_serving"]);
  if (perServing != null && measure) return (perServing * 100) / measure;
  // energy_100g is kilojoules. It is not a calorie count.
  return null;
}

export function parseOpenFoodFacts(payload: unknown, upc: string): FoodHit | null {
  if (!payload || typeof payload !== "object") return null;
  const product = (payload as { product?: Record<string, unknown> }).product;
  if (!product || typeof product !== "object") return null;
  const nutriments = (product.nutriments ?? {}) as Record<string, unknown>;
  const servingText = typeof product.serving_size === "string" ? product.serving_size : null;
  const size = servingText ? parsePackageSize(servingText) : { grams: null, ml: null };
  const measure = size.grams ?? size.ml;
  const parsed = nutrients(
    offKcalPer100g(nutriments, measure),
    num(nutriments.proteins_100g),
    num(nutriments.carbohydrates_100g),
    num(nutriments.fat_100g),
    nutriments.fiber_100g == null ? null : num(nutriments.fiber_100g),
  );
  if (!parsed) return null;
  const paired = pair(parsed, measure, true);
  const household = servingText ? parseServingLabel(servingText) : { quantity: null, unit: null };
  return {
    id: `off:${upc}`,
    name: typeof product.product_name === "string" && product.product_name.trim() ? product.product_name.trim() : "Packaged food",
    source: "open_food_facts",
    per100g: paired.per100g,
    serving: sizedServing(servingText, size.grams, size.ml),
    servings: servingText ? [servingEntry(servingText, size.grams, household.quantity, household.unit, size.ml)].filter((entry) => entry != null) : [],
    perServing: paired.perServing,
  };
}

function spoonNutrient(list: unknown[], names: string[]): number | null {
  for (const item of list) {
    if (!item || typeof item !== "object") continue;
    const row = item as Record<string, unknown>;
    const name = String(row.name ?? "").toLowerCase();
    if (!names.some((needle) => name.includes(needle))) continue;
    return num(row.amount);
  }
  return null;
}

export function parseSpoonacular(payload: unknown): FoodHit[] {
  const items = payload && typeof payload === "object" && Array.isArray((payload as { menuItems?: unknown }).menuItems)
    ? (payload as { menuItems: unknown[] }).menuItems
    : [];
  const hits: FoodHit[] = [];
  for (const item of items) {
    if (!item || typeof item !== "object") continue;
    const row = item as Record<string, unknown>;
    const nutrition = (row.nutrition ?? {}) as { nutrients?: unknown[] };
    const list = Array.isArray(nutrition.nutrients) ? nutrition.nutrients : [];
    const parsed = nutrients(
      spoonNutrient(list, ["calorie"]),
      spoonNutrient(list, ["protein"]),
      spoonNutrient(list, ["carbohydrate"]),
      spoonNutrient(list, ["fat"]),
      list.some((nutrient) => nutrient && typeof nutrient === "object" && String((nutrient as { name?: string }).name ?? "").toLowerCase().includes("fiber"))
        ? spoonNutrient(list, ["fiber"])
        : null,
    );
    if (!parsed || row.id == null) continue;
    const grams = num((row.servingSize as { size?: unknown } | undefined)?.size ?? row.servingSizeGrams) ;
    const paired = pair(parsed, grams, false);
    hits.push({
      id: `spoonacular:${row.id}`,
      name: typeof row.title === "string" ? row.title : "Menu item",
      source: "spoonacular",
      restaurant: typeof row.restaurantChain === "string" ? row.restaurantChain : undefined,
      per100g: paired.per100g,
      serving: { label: grams ? `${grams} g` : null, grams },
      servings: grams ? [{ label: `${grams} g`, grams, quantity: grams, unit: "g" }] : [],
      perServing: paired.perServing,
    });
  }
  return hits;
}

async function readJson(response: Response): Promise<unknown> {
  if (!response.ok) throw new HttpError(502, "The food lookup didn't come back");
  return response.json() as Promise<unknown>;
}

export async function searchUsda(query: string, fetchImpl: FetchLike = fetch): Promise<FoodHit[]> {
  const key = process.env.USDA_API_KEY?.trim();
  if (!key) throw new HttpError(503, "Food search is not configured");
  const url = new URL("https://api.nal.usda.gov/fdc/v1/foods/search");
  url.searchParams.set("api_key", key);
  url.searchParams.set("query", query);
  url.searchParams.set("pageSize", "10");
  const response = await fetchImpl(url, { signal: AbortSignal.timeout(15_000) });
  return parseUsdaFoods(await readJson(response));
}

export async function lookupBarcode(upc: string, fetchImpl: FetchLike = fetch): Promise<FoodHit | null> {
  const key = process.env.USDA_API_KEY?.trim();
  if (!key) throw new HttpError(503, "Barcode lookup is not configured");
  const url = new URL("https://api.nal.usda.gov/fdc/v1/foods/search");
  url.searchParams.set("api_key", key);
  url.searchParams.set("query", upc);
  url.searchParams.set("dataType", "Branded");
  url.searchParams.set("pageSize", "5");
  const usda = await fetchImpl(url, { signal: AbortSignal.timeout(15_000) });
  const branded = parseUsdaFoods(await readJson(usda))[0];
  if (branded) return branded;
  const off = await fetchImpl(`https://world.openfoodfacts.org/api/v2/product/${encodeURIComponent(upc)}.json`, {
    headers: { "User-Agent": "ABBL/1.0 (Steady)" },
    signal: AbortSignal.timeout(15_000),
  });
  if (off.status === 404) return null;
  if (!off.ok) throw new HttpError(502, "The food lookup didn't come back");
  return parseOpenFoodFacts(await off.json(), upc);
}

export async function searchRestaurants(query: string, fetchImpl: FetchLike = fetch): Promise<FoodHit[]> {
  const key = process.env.SPOONACULAR_API_KEY?.trim();
  if (!key) throw new HttpError(503, "Restaurant search is not configured");
  const url = new URL("https://api.spoonacular.com/food/menuItems/search");
  url.searchParams.set("apiKey", key);
  url.searchParams.set("query", query);
  url.searchParams.set("number", "8");
  const response = await fetchImpl(url, { signal: AbortSignal.timeout(15_000) });
  return parseSpoonacular(await readJson(response));
}
