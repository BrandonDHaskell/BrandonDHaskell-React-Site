import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { describe, expect, it, vi } from "vitest";
import ProjectDetail from "./ProjectDetail";
import type { ProjectDetailData } from "./ProjectDetail";

const project: ProjectDetailData = {
  name: "Test Project",
  summary: "summary",
  description: "description",
  liveSiteLink: "https://example.com/live",
  sourceCodeLink: "https://example.com/src",
  techList: ["Go"],
};

function renderDetail(onClose = vi.fn()) {
  const opener = document.createElement("button");
  opener.textContent = "open";
  document.body.appendChild(opener);
  opener.focus();

  const view = render(<ProjectDetail project={project} onClose={onClose} />);
  const focusable = screen
    .getByRole("dialog")
    .querySelectorAll<HTMLElement>("a[href], button:not([disabled])");
  return { ...view, onClose, opener, focusable };
}

describe("ProjectDetail", () => {
  it("closes on Escape", async () => {
    const { onClose } = renderDetail();
    await userEvent.keyboard("{Escape}");
    expect(onClose).toHaveBeenCalledOnce();
  });

  it("closes on a backdrop click but not a click inside the panel", async () => {
    const { onClose } = renderDetail();
    await userEvent.click(screen.getByText("description"));
    expect(onClose).not.toHaveBeenCalled();

    await userEvent.click(screen.getByRole("dialog"));
    expect(onClose).toHaveBeenCalledOnce();
  });

  it("moves focus into the dialog and wraps Tab at both ends", async () => {
    const { focusable } = renderDetail();
    const first = focusable[0];
    const last = focusable[focusable.length - 1];
    expect(focusable.length).toBeGreaterThan(1);
    expect(first).toHaveFocus();

    await userEvent.tab({ shift: true });
    expect(last).toHaveFocus();

    await userEvent.tab();
    expect(first).toHaveFocus();
  });

  it("locks body scroll and restores focus and scroll on unmount", () => {
    document.body.style.overflow = "auto";
    const { unmount, opener } = renderDetail();
    expect(document.body.style.overflow).toBe("hidden");

    unmount();
    expect(document.body.style.overflow).toBe("auto");
    expect(opener).toHaveFocus();
    opener.remove();
  });
});
