import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { describe, expect, it, vi } from "vitest";
import useTheme from "../hooks/useTheme";
import { ThemeProvider } from "./ThemeContext";

function stubPrefersDark(matches: boolean) {
  vi.stubGlobal(
    "matchMedia",
    vi.fn((query: string) => ({ matches, media: query })),
  );
}

function Probe() {
  const { dark, toggleTheme } = useTheme();
  return <button onClick={toggleTheme}>{dark ? "dark" : "light"}</button>;
}

function renderWithProvider() {
  render(
    <ThemeProvider>
      <Probe />
    </ThemeProvider>,
  );
  return screen.getByRole("button");
}

describe("ThemeProvider", () => {
  it("falls back to the OS preference when nothing is saved", () => {
    stubPrefersDark(true);
    expect(renderWithProvider()).toHaveTextContent("dark");
    expect(document.documentElement).toHaveClass("dark");
  });

  it("prefers a saved choice over the OS preference", () => {
    stubPrefersDark(true);
    localStorage.setItem("theme", "light");
    expect(renderWithProvider()).toHaveTextContent("light");
    expect(document.documentElement).not.toHaveClass("dark");
  });

  it("toggles the html class and persists the choice", async () => {
    stubPrefersDark(false);
    const button = renderWithProvider();

    await userEvent.click(button);
    expect(button).toHaveTextContent("dark");
    expect(document.documentElement).toHaveClass("dark");
    expect(localStorage.getItem("theme")).toBe("dark");

    await userEvent.click(button);
    expect(document.documentElement).not.toHaveClass("dark");
    expect(localStorage.getItem("theme")).toBe("light");
  });
});
