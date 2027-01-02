export const DEFAULT_COUNTRY_DIAL_DIGITS = "91";
export const DEFAULT_NATIONAL_PHONE_LENGTH = 10;

export const FIELD_LIMITS = {
  shopNameMax: 100,
  codeMax: 16,
  displayNameMax: 80,
  shortNameMax: 60,
  itemNameMax: 150,
  skuCodeMax: 40,
  nameMax: 120,
  deviceIdMax: 120,
  phoneMin: 10,
  phoneMax: 30,
  memberPhoneMax: 20,
  addressMax: 300,
  reasonMax: 300,
  notesMax: 500,
  paymentMethodMax: 40,
  syncPushBatchMax: 200,
} as const;

export const DEFAULT_UOMS = [
  { code: "PCS", name: "Piece" },
  { code: "DOZ", name: "Dozen" },
  { code: "PKT", name: "Packet" },
  { code: "BOX", name: "Box" },
  { code: "SET", name: "Set" },
  { code: "KG", name: "Kilogram" },
  { code: "GM", name: "Gram" },
  { code: "MTR", name: "Meter" },
  { code: "ROLL", name: "Roll" },
] as const;
