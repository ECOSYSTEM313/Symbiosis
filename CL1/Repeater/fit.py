"""R1 development only. Synthetic noise envelopes, no files or device input."""
import numpy as np

def batch(seed, count):
    rng = np.random.default_rng(seed)
    t = np.arange(512)[None,:]/512
    y = rng.integers(2, size=(count,1))
    def u(lo,hi):
        return rng.uniform(lo,hi,(count,1))
    bed = u(.15,.8)*(1+u(0,.45)*np.sin(2*np.pi*t*u(.2,2)+u(0,6)))
    age = t-u(.01,.86)
    hits = (age>=0)*np.exp(-np.maximum(0,age)/u(.025,.19))*u(.6,2.2)
    signal = (bed+y*hits)*rng.standard_normal((count,512))
    x = np.sqrt(np.mean(signal.reshape(count,8,64)**2,axis=2))
    x /= x.max(axis=1,keepdims=True)
    return np.column_stack([np.ones(count),1-x.mean(axis=1),
                            np.diff(x,axis=1).max(axis=1),
                            -np.diff(x,axis=1).min(axis=1),
                            1-x.min(axis=1)]),y[:,0]

x,y=batch(4101,6000)
w=np.zeros(5)
for _ in range(600):
    p=1/(1+np.exp(-x@w))
    w-=2*(x.T@(p-y)/len(y)+.0002*w)
v,z=batch(4102,2000)
print('weights', w)
print('synthetic validation, threshold 0.5', np.mean((v@w>=0)==z))
