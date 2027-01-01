import { PutObjectCommand, S3Client } from "@aws-sdk/client-s3";
import { getSignedUrl } from "@aws-sdk/s3-request-presigner";
import { getConfig } from "../config.js";

let s3Client: S3Client | null = null;

export function isR2Configured(): boolean {
  const cfg = getConfig();
  return Boolean(
    cfg.R2_ACCOUNT_ID &&
      cfg.R2_ACCESS_KEY_ID &&
      cfg.R2_SECRET_ACCESS_KEY &&
      cfg.R2_BUCKET_NAME &&
      cfg.R2_PUBLIC_BASE_URL,
  );
}

function getR2Client(): S3Client {
  if (s3Client) {
    return s3Client;
  }
  const cfg = getConfig();
  if (!isR2Configured()) {
    throw new Error("Cloudflare R2 is not configured");
  }
  s3Client = new S3Client({
    region: "auto",
    endpoint: `https://${cfg.R2_ACCOUNT_ID}.r2.cloudflarestorage.com`,
    credentials: {
      accessKeyId: cfg.R2_ACCESS_KEY_ID!,
      secretAccessKey: cfg.R2_SECRET_ACCESS_KEY!,
    },
  });
  return s3Client;
}

export async function createItemImageUploadUrl(params: {
  shopId: string;
  itemId: string;
  contentType: string;
}): Promise<{
  uploadUrl: string;
  publicUrl: string;
  objectKey: string;
  expiresInSeconds: number;
}> {
  const cfg = getConfig();
  const ext = params.contentType === "image/png" ? "png" : params.contentType === "image/webp" ? "webp" : "jpg";
  const objectKey = `shops/${params.shopId}/items/${params.itemId}.${ext}`;
  const expiresInSeconds = 300;

  const command = new PutObjectCommand({
    Bucket: cfg.R2_BUCKET_NAME!,
    Key: objectKey,
    ContentType: params.contentType,
    CacheControl: "public, max-age=86400",
  });

  const uploadUrl = await getSignedUrl(getR2Client(), command, { expiresIn: expiresInSeconds });
  const baseUrl = cfg.R2_PUBLIC_BASE_URL!.replace(/\/+$/, "");

  return {
    uploadUrl,
    publicUrl: `${baseUrl}/${objectKey}`,
    objectKey,
    expiresInSeconds,
  };
}
