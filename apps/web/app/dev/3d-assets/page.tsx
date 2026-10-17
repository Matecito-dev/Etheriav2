import { notFound } from "next/navigation";
import { ThreeAssetGallery } from "@/components/village/ThreeAssetGallery";

export default function ThreeAssetsPage() {
  if (process.env.NODE_ENV === "production") notFound();
  return <ThreeAssetGallery />;
}
