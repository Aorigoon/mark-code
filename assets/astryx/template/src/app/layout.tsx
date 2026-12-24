import './globals.css';
import {Providers} from './providers';

export const metadata = {title: 'Mark App'};

export default function RootLayout({children}: {children: React.ReactNode}) {
  return (
    <html lang="en">
      <body>
        <Providers>{children}</Providers>
      </body>
    </html>
  );
}
