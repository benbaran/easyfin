"use strict";

// Reads what the app put after the # of an invitation link. Returns null when part of it is missing.
function readInvitation(code) {
  if (!/^[A-Za-z0-9_-]+$/.test(code)) return null;
  try {
    const bytes = atob(code.replace(/-/g, "+").replace(/_/g, "/"));
    const text = decodeURIComponent(
      Array.from(bytes, (byte) => "%" + byte.charCodeAt(0).toString(16).padStart(2, "0")).join("")
    );
    const { l: library, a: addresses, u: username, p: password } = JSON.parse(text);
    const isComplete = [library, username, password].every((value) => typeof value === "string" && value)
      && Array.isArray(addresses) && addresses.length > 0
      && addresses.every((address) => /^https?:\/\//.test(address));
    return isComplete ? { library, addresses, username, password } : null;
  } catch {
    return null;
  }
}

function openingLink(code) {
  return "easyfin://invite?code=" + code;
}

// The same addresses that JellyfinURL.isHomeOnly recognizes in the app.
function isHomeOnly(address) {
  const host = (/^https?:\/\/(\[[^\]]*\]|[^/:]*)/.exec(address.toLowerCase()) || ["", ""])[1];
  if (host.startsWith("[")) return /^\[(::1\]|f[cd]|fe[89ab])/.test(host);
  if (/^\d+\.\d+\.\d+\.\d+$/.test(host)) {
    return /^(10|127)\.|^169\.254\.|^192\.168\.|^172\.(1[6-9]|2\d|3[01])\.|^100\.(6[4-9]|[7-9]\d|1[01]\d|12[0-7])\./.test(host);
  }
  return !host.includes(".") || /\.(local|lan|home|internal|arpa)$/.test(host);
}

function show() {
  const element = (id) => document.getElementById(id);
  const code = location.hash.slice(1);
  const invitation = readInvitation(code);
  element("problem").hidden = invitation !== null;
  element("steps").hidden = invitation === null;
  if (!invitation) return;

  // Anyone can write a link, so everything from it is shown as plain text.
  element("welcome").textContent = invitation.username + ", you're invited";
  element("intro").textContent = "Watch movies and shows from " + invitation.library + " on your iPhone, iPad, or Apple TV.";
  element("open").href = openingLink(code);
  // Without the app, browsers only say that the address is invalid.
  element("open").onclick = () => {
    setTimeout(() => { element("not-opened").hidden = document.visibilityState !== "visible"; }, 2500);
  };
  element("addresses").textContent = invitation.addresses.join(" or ");
  element("username").textContent = invitation.username;
  element("password").textContent = invitation.password;

  const isAvailable = element("install").getAttribute("href") !== "";
  element("get").hidden = !isAvailable;
  element("get-note").hidden = !isAvailable;
  element("get-later").hidden = isAvailable;
  element("home-only").hidden = !invitation.addresses.every(isHomeOnly);
  // An iPad says it's a Mac, but no Mac has a touchscreen.
  const isAppleMobile = /iPhone|iPad|iPod/.test(navigator.userAgent)
    || (navigator.userAgent.includes("Macintosh") && navigator.maxTouchPoints > 1);
  element("wrong-device").hidden = isAppleMobile;
}

if (typeof document !== "undefined") {
  show();
  addEventListener("hashchange", show);
}
