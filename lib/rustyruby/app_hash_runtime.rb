module RustyRuby
  module AppHashes
    HASH_RUNTIME = <<~RUST
      #[allow(dead_code)]
      #[derive(Clone, Debug)]
      struct R2rHash<K,V>(std::rc::Rc<std::cell::RefCell<R2rHashData<K,V>>>);
      #[derive(Debug)]
      struct R2rHashData<K,V> {
          entries: Vec<Option<(K,V)>>,
          indices: std::collections::HashMap<K,usize>,
          default: Option<V>,
          iterators: usize
      }
      impl<K: Eq + std::hash::Hash,V> R2rHashData<K,V> {
          fn compact_entries(&mut self) {
              let deleted = self.entries.len() - self.indices.len();
              if deleted == 0 || deleted < self.indices.len() { return; }
              self.entries.retain(Option::is_some);
              for (index, entry) in self.entries.iter().enumerate() {
                  let (key, _) = entry.as_ref().unwrap();
                  *self.indices.get_mut(key).unwrap() = index;
              }
          }
      }
      #[allow(dead_code)]
      impl<K: Eq + std::hash::Hash + Clone,V: Clone + PartialEq> PartialEq for R2rHash<K,V> {
          fn eq(&self, other: &Self) -> bool {
              self.len() == other.len() && self.entries().iter().all(|(k,v)| other.get(k).as_ref() == Some(v))
          }
      }
      #[allow(dead_code)]
      impl<K: Eq + std::hash::Hash + Clone,V: Clone> R2rHash<K,V> {
          fn new(default: Option<V>) -> Self {
              Self(std::rc::Rc::new(std::cell::RefCell::new(R2rHashData {
                  entries: Vec::new(), indices: std::collections::HashMap::new(), default, iterators: 0
              })))
          }
          fn get<Q: ?Sized + Eq + std::hash::Hash>(&self, key: &Q) -> Option<V> where K: std::borrow::Borrow<Q> {
              let data = self.0.borrow();
              data.indices.get(key).map(|&index| data.entries[index].as_ref().unwrap().1.clone())
          }
          fn string_empty(&self, key: &K, fallback: &str) -> bool where V: AsRef<str> {
              let data = self.0.borrow();
              data.indices.get(key).map_or_else(|| fallback.is_empty(), |&i| {
                  data.entries[i].as_ref().unwrap().1.as_ref().is_empty()
              })
          }
          fn contains_key<Q: ?Sized + Eq + std::hash::Hash>(&self, key: &Q) -> bool where K: std::borrow::Borrow<Q> {
              self.0.borrow().indices.contains_key(key)
          }
          fn default_value(&self) -> Option<V> { self.0.borrow().default.clone() }
          fn entries(&self) -> Vec<(K,V)> { self.0.borrow().entries.iter().flatten().cloned().collect() }
          fn keys(&self) -> Vec<K> { self.0.borrow().entries.iter().flatten().map(|(k,_)| k.clone()).collect() }
          fn values(&self) -> Vec<V> { self.0.borrow().entries.iter().flatten().map(|(_,v)| v.clone()).collect() }
          fn iter(&self) -> R2rHashIter<K,V> {
              self.0.borrow_mut().iterators += 1;
              R2rHashIter { data: self.0.clone(), index: 0 }
          }
          fn len(&self) -> usize { self.0.borrow().indices.len() }
          fn is_empty(&self) -> bool { self.0.borrow().indices.is_empty() }
          fn set(&self, key: K, value: V) {
              let mut data = self.0.borrow_mut();
              if let Some(&index) = data.indices.get(&key) {
                  data.entries[index].as_mut().unwrap().1 = value;
              } else {
                  assert!(data.iterators == 0, "cannot add a new key during hash iteration");
                  let index = data.entries.len();
                  data.indices.insert(key.clone(), index);
                  data.entries.push(Some((key,value)));
              }
          }
          fn remove<Q: ?Sized + Eq + std::hash::Hash>(&self, key: &Q) -> Option<V> where K: std::borrow::Borrow<Q> {
              let mut data = self.0.borrow_mut();
              let index = data.indices.remove(key)?;
              /* Keep indices stable while another call is iterating over this hash. */
              let (_, value) = data.entries[index].take().unwrap();
              if data.iterators == 0 { data.compact_entries(); }
              Some(value)
          }
          fn clear(&self) {
              let mut data = self.0.borrow_mut();
              data.entries.clear();
              data.indices.clear();
          }
          fn replace(&self, other: &Self) {
              if std::rc::Rc::ptr_eq(&self.0, &other.0) { return; }
              let mut data = self.0.borrow_mut();
              assert!(data.iterators == 0, "cannot replace hash during iteration");
              let other = other.0.borrow();
              data.entries.clone_from(&other.entries);
              data.indices.clone_from(&other.indices);
              data.default.clone_from(&other.default);
              data.compact_entries();
          }
          fn merge_entry(&self, key: K, value: V, conflict: impl FnOnce(&K,V,V) -> V) {
              if let Some(old) = self.get(&key) {
                  let guard = self.iter();
                  let value = conflict(&key, old, value);
                  drop(guard);
                  if self.contains_key(&key) { self.set(key, value); }
              } else {
                  self.set(key, value);
              }
          }
      }
      struct R2rHashIter<K: Eq + std::hash::Hash,V> {
          data: std::rc::Rc<std::cell::RefCell<R2rHashData<K,V>>>,
          index: usize
      }
      impl<K: Eq + std::hash::Hash + Clone,V: Clone> Iterator for R2rHashIter<K,V> {
          type Item = (K,V);
          fn next(&mut self) -> Option<Self::Item> {
              let data = self.data.borrow();
              while let Some(entry) = data.entries.get(self.index) {
                  self.index += 1;
                  if let Some(pair) = entry { return Some(pair.clone()); }
              }
              None
          }
      }
      impl<K: Eq + std::hash::Hash,V> Drop for R2rHashIter<K,V> {
          fn drop(&mut self) {
              let mut data = self.data.borrow_mut();
              data.iterators -= 1;
              if data.iterators == 0 { data.compact_entries(); }
          }
      }
      #[allow(dead_code)]
      impl<K: Eq + std::hash::Hash + Clone,T: Clone> R2rHash<K,Vec<T>> {
          fn append(&self, key: K, value: T) {
              let mut data = self.0.borrow_mut();
              if let Some(&index) = data.indices.get(&key) {
                  data.entries[index].as_mut().unwrap().1.push(value);
              } else {
                  assert!(data.iterators == 0, "cannot add a new key during hash iteration");
                  let index = data.entries.len();
                  data.indices.insert(key.clone(), index);
                  data.entries.push(Some((key,vec![value])));
              }
          }
      }
    RUST
  end
end
