/**
 * Creates and displays the login screen.
 */

import LoginScreen from "../components/login/LoginScreen.tsx";
import { logManager } from "../managers/system/logManager.ts";
import { AppContext } from "../app.ts";

const LOG_TAG = "LoginScreen";
const FALLBACK_SIGN_IN_URL = "https://intel.ingress.com/";

export default function loadLoginScreen(appContext: AppContext): void {
  logManager.debug(LOG_TAG, "Loading");

  const extractedSignInUrl = extractSignInUrl();
  if (!extractedSignInUrl) {
    logManager.warn(LOG_TAG, "Could not find sign-in URL in original page; falling back to Intel root");
  }
  const signInUrl = extractedSignInUrl ?? FALLBACK_SIGN_IN_URL;

  if (appContext.splashScreenController) appContext.splashScreenController.deinit();
  document.body = document.createElement("body");
  document.body.appendChild(LoginScreen({ signInUrl }));
}

function extractSignInUrl(): string | undefined {
  return document.querySelector<HTMLAnchorElement>(
    "a[href^='https://login.ingress.com/authorize']",
  )?.href;
}
