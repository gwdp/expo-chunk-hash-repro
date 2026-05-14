import { lazy, Suspense } from 'react';
import { Text, View } from 'react-native';

const HeavyComponent = lazy(() =>
  import('../components/HeavyComponent').then((m) => ({ default: m.HeavyComponent }))
);

export default function Index() {
  return (
    <View>
      <Text>Chunk hash repro</Text>
      <Suspense fallback={<Text>Loading…</Text>}>
        <HeavyComponent />
      </Suspense>
    </View>
  );
}
