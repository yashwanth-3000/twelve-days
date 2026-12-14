import Desk from "@/components/desk/Desk";
import "./desk.css";

// Every desk page shares this layout. It stays mounted across navigation, so the login, the plan and the
// tab marker carry over from page to page.
export default function DeskLayout({ children }: { children: React.ReactNode }) {
  return <Desk>{children}</Desk>;
}
