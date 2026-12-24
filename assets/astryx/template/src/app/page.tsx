import {Card} from '@astryxdesign/core/Card';
import {Heading} from '@astryxdesign/core/Heading';
import {Text} from '@astryxdesign/core/Text';

export default function Page() {
  return (
    <main style={{maxWidth: 960, margin: '0 auto', padding: 32}}>
      <Card>
        <Heading level={1}>Mark App</Heading>
        <Text type="supporting">Astryx template — page.tsx badal kar app banao.</Text>
      </Card>
    </main>
  );
}
