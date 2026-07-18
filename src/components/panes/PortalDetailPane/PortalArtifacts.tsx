import type { PortalData } from "../../../types/iitc/portal.ts";
import { h } from "../../../utils/dom.ts";

const PortalArtifacts = ({ data }: { data: PortalData }) => {
  const artifactDetail = data.artifactDetail;
  const shards = artifactDetail && artifactDetail.fragments.length > 0
    ? `${artifactDetail.displayName} #${artifactDetail.fragments.join(", ")}`
    : "Not available";

  return (
    <div style={{ paddingTop: "20px", alignSelf: "stretch", display: artifactDetail ? "block" : "none" }}>
      <div style={{ display: "flex", flexDirection: "row", alignItems: "center", justifyContent: "flex-start", gap: "8px" }}>
        <div style={{ height: "16px", fontSize: "12px" }}>Shards</div>
        <div style={{ height: "16px", fontSize: "12px", color: "#ccc" }}>{shards}</div>
      </div>
    </div>
  );
};

export default PortalArtifacts;
