(() => {
  "use strict";

  const header = document.querySelector(".site-header");
  const navToggle = document.getElementById("nav-toggle");
  const nav = document.getElementById("site-nav");

  /* Mobile navigation */
  const setNavOpen = (open) => {
    if (!nav || !navToggle) return;
    nav.classList.toggle("is-open", open);
    document.body.classList.toggle("nav-open", open);
    navToggle.setAttribute("aria-expanded", String(open));
  };

  if (nav && navToggle) {
    navToggle.addEventListener("click", () => {
      setNavOpen(navToggle.getAttribute("aria-expanded") !== "true");
    });

    nav.addEventListener("click", (event) => {
      if (event.target.closest("a")) setNavOpen(false);
    });

    document.addEventListener("keydown", (event) => {
      if (event.key === "Escape" && nav.classList.contains("is-open")) {
        setNavOpen(false);
        navToggle.focus();
      }
    });

    document.addEventListener("click", (event) => {
      if (
        nav.classList.contains("is-open") &&
        !nav.contains(event.target) &&
        !navToggle.contains(event.target)
      ) {
        setNavOpen(false);
      }
    });

    window.addEventListener("resize", () => {
      if (window.innerWidth > 900) setNavOpen(false);
    });
  }

  /* Copy-to-clipboard buttons */
  const copyTimers = new WeakMap();

  const resetCopyButton = (button) => {
    const timer = copyTimers.get(button);
    if (timer) {
      clearTimeout(timer);
      copyTimers.delete(button);
    }
    button.classList.remove("is-copied");
    const label = button.querySelector("[data-copy-label]");
    if (label) label.textContent = "Copy";
    button.setAttribute("aria-label", "Copy command");
  };

  const fallbackCopy = (text) => {
    const textarea = document.createElement("textarea");
    textarea.value = text;
    textarea.setAttribute("readonly", "");
    textarea.style.position = "fixed";
    textarea.style.top = "-1000px";
    textarea.style.opacity = "0";
    document.body.appendChild(textarea);
    textarea.select();
    const ok = document.execCommand("copy");
    textarea.remove();
    if (!ok) throw new Error("copy failed");
  };

  const copyText = async (text) => {
    if (navigator.clipboard && window.isSecureContext) {
      try {
        await navigator.clipboard.writeText(text);
        return;
      } catch {
        /* fall back to execCommand below */
      }
    }
    fallbackCopy(text);
  };

  document.querySelectorAll("[data-copy]").forEach((button) => {
    resetCopyButton(button);
    button.addEventListener("click", async () => {
      const block = button.closest(".code-block, .terminal-card");
      const code = block ? block.querySelector("pre code, pre") : null;
      if (!code) return;
      try {
        await copyText(code.innerText);
        const label = button.querySelector("[data-copy-label]");
        button.classList.add("is-copied");
        if (label) label.textContent = "Copied";
        button.setAttribute("aria-label", "Copied");
        const timer = setTimeout(() => resetCopyButton(button), 1800);
        copyTimers.set(button, timer);
      } catch {
        /* ignore clipboard failures */
      }
    });
  });

  /* Header shadow on scroll */
  const onScroll = () => {
    if (header) header.classList.toggle("is-scrolled", window.scrollY > 8);
  };
  onScroll();
  window.addEventListener("scroll", onScroll, { passive: true });

  /* Highlight the current section in the nav */
  const navLinks = nav
    ? Array.from(nav.querySelectorAll('a[href^="#"]:not(.nav-cta)'))
    : [];
  const sections = navLinks
    .map((link) => document.querySelector(link.getAttribute("href")))
    .filter(Boolean);

  if ("IntersectionObserver" in window && sections.length) {
    const setActive = (id) => {
      navLinks.forEach((link) => {
        const active = link.getAttribute("href") === `#${id}`;
        link.classList.toggle("is-active", active);
        if (active) link.setAttribute("aria-current", "location");
        else link.removeAttribute("aria-current");
      });
    };

    const observer = new IntersectionObserver(
      (entries) => {
        const visible = entries
          .filter((entry) => entry.isIntersecting)
          .sort((a, b) => b.intersectionRatio - a.intersectionRatio);
        if (visible[0]) setActive(visible[0].target.id);
      },
      { rootMargin: "-25% 0px -60% 0px", threshold: [0, 0.15, 0.4] }
    );

    sections.forEach((section) => observer.observe(section));
  }
})();
