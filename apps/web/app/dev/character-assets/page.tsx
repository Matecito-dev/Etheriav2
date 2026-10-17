import { notFound } from "next/navigation";
import { CharacterAssetGallery } from "@/components/village/CharacterAssetGallery";

export default function CharacterAssetsPage() {
  if (process.env.NODE_ENV === "production") notFound();
  return <CharacterAssetGallery />;
}
