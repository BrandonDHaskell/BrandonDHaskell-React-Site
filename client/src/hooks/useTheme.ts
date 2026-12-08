import { createContext, useContext } from "react";

interface ThemeContextValue {
  dark: boolean;
  toggleTheme: () => void;
}

export const ThemeContext = createContext<ThemeContextValue>({
  dark: false,
  toggleTheme: () => {},
});

const useTheme = () => useContext(ThemeContext);

export default useTheme;
