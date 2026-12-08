import { h } from "../../utils/dom.ts";
import LoginButton from "./LoginButton.tsx";

const LEARN_MORE_URL = "https://support.ingress.com/hc";

const LoginActions = ({ signInUrl }: { signInUrl: string }): HTMLElement => {
  return (
    <div
      style={{
        marginTop: "24px",
        display: "flex",
        alignContents: "center",
        flexWrap: "wrap",
        gap: "16px",
      }}
    >
      <LoginButton href={signInUrl}>Sign in</LoginButton>
      <LoginButton href={LEARN_MORE_URL} variant="secondary">Learn More</LoginButton>
    </div>
  ) as HTMLElement;
};

export default LoginActions;
