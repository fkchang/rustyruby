module RustyRuby
  module AppHashes
    HASH_RUNTIME = <<~RUST
      #[allow(dead_code)]
      #[derive(Clone, Debug)]
      struct R2rHash<K,V>(std::rc::Rc<std::cell::RefCell<R2rHashData<K,V>>>);
      #[derive(Debug)]
      struct R2rHashData<K,V> { entries: Vec<(K,V)>, indices: std::collections::HashMap<K,usize>, default: Option<V>, iterators: usize }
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
              data.indices.get(key).map(|&index| data.entries[index].1.clone())
          }
          fn contains_key<Q: ?Sized + Eq + std::hash::Hash>(&self, key: &Q) -> bool where K: std::borrow::Borrow<Q> {
              self.0.borrow().indices.contains_key(key)
          }
          fn default_value(&self) -> Option<V> { self.0.borrow().default.clone() }
          fn entries(&self) -> Vec<(K,V)> { self.0.borrow().entries.clone() }
          fn keys(&self) -> Vec<K> { self.0.borrow().entries.iter().map(|(k,_)| k.clone()).collect() }
          fn values(&self) -> Vec<V> { self.0.borrow().entries.iter().map(|(_,v)| v.clone()).collect() }
          fn iter(&self) -> R2rHashIter<K,V> {
              self.0.borrow_mut().iterators += 1;
              R2rHashIter { data: self.0.clone(), index: 0 }
          }
          fn len(&self) -> usize { self.0.borrow().entries.len() }
          fn is_empty(&self) -> bool { self.0.borrow().entries.is_empty() }
          fn set(&self, key: K, value: V) {
              let mut data = self.0.borrow_mut();
              if let Some(&index) = data.indices.get(&key) {
                  data.entries[index].1 = value;
              } else {
                  assert!(data.iterators == 0, "cannot add a new key during hash iteration");
                  let index = data.entries.len();
                  data.indices.insert(key.clone(), index);
                  data.entries.push((key,value));
              }
          }
      }
      struct R2rHashIter<K,V> { data: std::rc::Rc<std::cell::RefCell<R2rHashData<K,V>>>, index: usize }
      impl<K: Clone,V: Clone> Iterator for R2rHashIter<K,V> {
          type Item = (K,V);
          fn next(&mut self) -> Option<Self::Item> {
              let result = self.data.borrow().entries.get(self.index).cloned();
              if result.is_some() { self.index += 1; }
              result
          }
      }
      impl<K,V> Drop for R2rHashIter<K,V> {
          fn drop(&mut self) { self.data.borrow_mut().iterators -= 1; }
      }
      #[allow(dead_code)]
      impl<K: Eq + std::hash::Hash + Clone,T: Clone> R2rHash<K,Vec<T>> {
          fn append(&self, key: K, value: T) {
              let mut data = self.0.borrow_mut();
              if let Some(&index) = data.indices.get(&key) {
                  data.entries[index].1.push(value);
              } else {
                  assert!(data.iterators == 0, "cannot add a new key during hash iteration");
                  let index = data.entries.len();
                  data.indices.insert(key.clone(), index);
                  data.entries.push((key,vec![value]));
              }
          }
      }
    RUST
  end
end
