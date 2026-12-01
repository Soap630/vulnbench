// Expand the historical module selector using the fixture target.
mod cfg_if {
    macro_rules! cfg_if {
        (if #[cfg($condition:meta)] { $($item:item)* } else $($rest:tt)*) => {
            $(#[cfg($condition)] $item)*
            #[cfg(not($condition))]
            $crate::cfg_if::cfg_if! { $($rest)* }
        };
        ({ $($item:item)* }) => { $($item)* };
    }
    pub(crate) use cfg_if;
}
