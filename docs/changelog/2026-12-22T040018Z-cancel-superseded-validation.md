# Cancel superseded pull request validation

A new Validate run for a pull request cancels earlier validation for that
same PR to free shared runner capacity. Main pushes and manual runs each
get a unique group. The existing jobs and fork checks stay unchanged.

Local checks covered the workflow structure and grouping rules. Confirm
runner teardown on the next pair of overlapping PR updates.
