// The Twelve Days logo: a gift tag marked 12 on the brand green. The file is 96px so it stays sharp at
// the 24px and 32px it is shown at on high-density screens; importing it lets Next.js add /twelvedays/.
import logo from "@/assets/logo.png";

export function Mark({ size = 24 }: { size?: number }) {
  return <img className="mark" src={logo.src} width={size} height={size} alt="" aria-hidden="true" />;
}
